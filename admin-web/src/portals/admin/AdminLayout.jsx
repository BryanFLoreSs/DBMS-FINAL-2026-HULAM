import React, { useCallback, useState } from 'react';
import { sendNotificationEmail } from '../../lib/notifications.js';
import { reportWebError } from '../../lib/telemetry.js';
import { BrandMark, ConfirmDialog, StatusAlert } from '../../components/SharedUi.jsx';
import { NotificationBell } from '../../components/NotificationBell.jsx';
import { ResidentIdPreviewModal } from '../../components/ResidentIdPreviewModal.jsx';
import { BusinessOverview } from './BusinessOverview.jsx';
import { SystemHealthView } from './SystemHealthView.jsx';
import { NotificationsView } from './NotificationsView.jsx';
import { AccountsView } from './AccountsView.jsx';
import { ListingsView } from './ListingsView.jsx';
import { TransactionsView } from './TransactionsView.jsx';

function NavIcon({ id }) {
  const props = {
    width: 17,
    height: 17,
    viewBox: '0 0 24 24',
    fill: 'none',
    stroke: 'currentColor',
    strokeWidth: 2,
    strokeLinecap: 'round',
    strokeLinejoin: 'round',
    'aria-hidden': true,
    className: 'sidebar-icon',
  };
  switch (id) {
    case 'overview':
      return <svg {...props}><rect x="3" y="3" width="7" height="9" rx="1" /><rect x="14" y="3" width="7" height="5" rx="1" /><rect x="14" y="12" width="7" height="9" rx="1" /><rect x="3" y="16" width="7" height="5" rx="1" /></svg>;
    case 'health':
      return <svg {...props}><path d="M22 12h-4l-3 9L9 3l-3 9H2" /></svg>;
    case 'notifications':
      return <svg {...props}><path d="M4 4h16c1.1 0 2 .9 2 2v12c0 1.1-.9 2-2 2H4c-1.1 0-2-.9-2-2V6c0-1.1.9-2 2-2z" /><polyline points="22,6 12,13 2,6" /></svg>;
    case 'accounts':
      return <svg {...props}><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2" /><circle cx="9" cy="7" r="4" /><path d="M22 21v-2a4 4 0 0 0-3-3.87" /><path d="M16 3.13a4 4 0 0 1 0 7.75" /></svg>;
    case 'listings':
      return <svg {...props}><path d="M21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16z" /></svg>;
    default:
      return <svg {...props}><rect x="2" y="5" width="20" height="14" rx="2" /><line x1="2" y1="10" x2="22" y2="10" /></svg>;
  }
}

const NAV_ITEMS = [
  { id: 'overview', label: 'Business Overview', path: '/admin/overview' },
  { id: 'health', label: 'System Health', path: '/admin/health' },
  { id: 'notifications', label: 'Notifications & Email', path: '/admin/notifications' },
  { id: 'accounts', label: 'Accounts & Team', path: '/admin/accounts' },
  { id: 'listings', label: 'Listings', path: '/admin/listings' },
  { id: 'transactions', label: 'Transactions', path: '/admin/transactions' },
];

export default function AdminLayout({
  client,
  administrator,
  section,
  onNavigate,
  onSignOut,
}) {
  const [busy, setBusy] = useState(false);
  const [refreshKey, setRefreshKey] = useState(0);
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');
  const [confirmDialog, setConfirmDialog] = useState(null);
  const [idPreview, setIdPreview] = useState(null);

  const handleError = useCallback(message => {
    setError(message);
  }, []);

  const handleNotice = useCallback(message => {
    setNotice(message);
  }, []);

  async function runAction(operation, successMsg) {
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const res = await operation();
      if (res?.error) throw res.error;
      if (successMsg) setNotice(successMsg);
      setRefreshKey(v => v + 1);
      return true;
    } catch (problem) {
      setError(problem?.message || 'Action could not be completed.');
      reportWebError(client, 'web_admin', 'admin_action', problem);
      return false;
    } finally {
      setBusy(false);
    }
  }

  async function loadIdPreview(account) {
    setIdPreview({ account, url: '', loading: true, error: '' });
    try {
      const { data, error: signErr } = await client.storage
        .from('resident-ids')
        .createSignedUrl(account.id_document_path, 300);
      if (signErr) throw signErr;
      setIdPreview({ account, url: data.signedUrl, loading: false, error: '' });
    } catch (problem) {
      setIdPreview({
        account,
        url: '',
        loading: false,
        error: problem?.message || 'Could not load ID photo.',
      });
    }
  }

  async function handleVerifyId(account) {
    const ok = await runAction(
      () => client.rpc('review_resident_verification', {
        target_user_id: account.user_id,
        decision: 'verified',
        notes: null,
      }),
      `${account.full_name} verified.`,
    );
    if (ok) {
      void sendNotificationEmail(client, {
        audience: 'user',
        recipient_user_id: account.user_id,
        category: 'id_verification',
        title: 'Your Barangay 10 ID is verified',
        body: 'Your HULAM resident profile is now verified. You can list equipment and submit borrowing or rental requests in the app.',
        send_email: true,
      }).catch(() => {});
    }
    return ok;
  }

  async function handleRejectId(account, notes) {
    const ok = await runAction(
      () => client.rpc('review_resident_verification', {
        target_user_id: account.user_id,
        decision: 'rejected',
        notes,
      }),
      `${account.full_name}'s Barangay ID rejected.`,
    );
    if (ok) {
      void sendNotificationEmail(client, {
        audience: 'user',
        recipient_user_id: account.user_id,
        category: 'id_verification',
        title: 'Barangay ID verification needs resubmission',
        body: `Your Barangay ID submission could not be approved. Reason: ${notes}. Please upload a clearer photo in the HULAM mobile app.`,
        send_email: true,
      }).catch(() => {});
    }
    return ok;
  }

  const activeNav = NAV_ITEMS.find(item => item.id === section) || NAV_ITEMS[0];

  return (
    <div className="portal-shell">
      <a className="skip-link" href="#admin-content">Skip to content</a>
      <aside className="sidebar" aria-label="Admin navigation">
        <div className="sidebar-brand">
          <BrandMark size={38} />
          <div>
            <h1>HULAM Admin</h1>
            <p>System Admin</p>
          </div>
        </div>

        <nav className="sidebar-nav">
          {NAV_ITEMS.map(item => (
            <button
              key={item.id}
              type="button"
              className="sidebar-link"
              aria-current={section === item.id ? 'page' : undefined}
              onClick={() => onNavigate(item.path)}
            >
              <NavIcon id={item.id} />
              <span>{item.label}</span>
            </button>
          ))}
        </nav>

        <div className="sidebar-footer">
          <div className="sidebar-user">
            <strong>{administrator.full_name}</strong>
            <span className="muted">Full platform access</span>
          </div>
          <button
            type="button"
            className="quiet compact"
            onClick={() => onNavigate('/moderator/listings')}
          >
            Open Moderator Queues →
          </button>
          <button type="button" className="compact" onClick={onSignOut} disabled={busy}>
            Sign out
          </button>
        </div>
      </aside>

      <div className="portal-main">
        <div className="portal-topbar">
          <div className="portal-topbar-title">
            <strong>{activeNav.label}</strong>
            <span className="muted">Barangay 10 · Platform Control</span>
          </div>
          <div className="topbar-actions">
            <NotificationBell
              client={client}
              refreshKey={refreshKey}
              onNavigate={onNavigate}
            />
            <button
              type="button"
              className="quiet compact"
              disabled={busy}
              onClick={() => { setNotice(''); setError(''); setRefreshKey(v => v + 1); }}
            >
              Refresh
            </button>
          </div>
        </div>

        {(notice || error) && (
          <div className="portal-alerts" aria-live="polite">
            {notice && <StatusAlert kind="notice" onDismiss={() => setNotice('')}>{notice}</StatusAlert>}
            {error && <StatusAlert kind="error" onDismiss={() => setError('')}>{error}</StatusAlert>}
          </div>
        )}

        <main id="admin-content" className="portal-body">
          {section === 'overview' && (
            <BusinessOverview client={client} refreshKey={refreshKey} onError={handleError} />
          )}
          {section === 'health' && (
            <SystemHealthView
              client={client}
              refreshKey={refreshKey}
              onNotice={handleNotice}
              onError={handleError}
              onConfirm={setConfirmDialog}
            />
          )}
          {section === 'notifications' && (
            <NotificationsView
              client={client}
              refreshKey={refreshKey}
              onNotice={handleNotice}
              onError={handleError}
            />
          )}
          {section === 'accounts' && (
            <AccountsView
              client={client}
              refreshKey={refreshKey}
              busy={busy}
              onRunAction={runAction}
              onConfirm={setConfirmDialog}
              onInspectId={loadIdPreview}
              onNotice={handleNotice}
              onError={handleError}
            />
          )}
          {section === 'listings' && (
            <ListingsView
              client={client}
              administrator={administrator}
              refreshKey={refreshKey}
              busy={busy}
              onRunAction={runAction}
              onNotice={handleNotice}
              onError={handleError}
            />
          )}
          {section === 'transactions' && (
            <TransactionsView
              client={client}
              refreshKey={refreshKey}
              busy={busy}
              onRunAction={runAction}
              onConfirm={setConfirmDialog}
              onNotice={handleNotice}
              onError={handleError}
            />
          )}
        </main>
      </div>

      <ConfirmDialog
        dialog={confirmDialog}
        busy={busy}
        onCancel={() => setConfirmDialog(null)}
        onConfirm={async () => {
          const fn = confirmDialog?.onConfirm;
          setConfirmDialog(null);
          if (fn) await fn();
        }}
      />

      <ResidentIdPreviewModal
        preview={idPreview}
        busy={busy}
        canDecide={true}
        onRetry={() => idPreview?.account && loadIdPreview(idPreview.account)}
        onClose={() => setIdPreview(null)}
        onVerify={handleVerifyId}
        onReject={handleRejectId}
      />
    </div>
  );
}
