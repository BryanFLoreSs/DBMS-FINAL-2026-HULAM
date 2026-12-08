import React, { useCallback, useState } from 'react';
import { reportWebError } from '../../lib/telemetry.js';
import { BrandMark, ConfirmDialog, StatusAlert } from '../../components/SharedUi.jsx';
import { ResidentIdPreviewModal } from '../../components/ResidentIdPreviewModal.jsx';
import { BusinessOverview } from './BusinessOverview.jsx';
import { SystemHealthView } from './SystemHealthView.jsx';
import { AccountsView } from './AccountsView.jsx';
import { ListingsView } from './ListingsView.jsx';
import { TransactionsView } from './TransactionsView.jsx';

const NAV_ITEMS = [
  { id: 'overview', label: 'Business Overview', path: '/admin/overview' },
  { id: 'health', label: 'System Health (APM)', path: '/admin/health' },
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

  function handleVerifyId(account) {
    return runAction(
      () => client.rpc('review_resident_verification', {
        target_user_id: account.user_id,
        decision: 'verified',
        notes: null,
      }),
      `${account.full_name} verified.`,
    );
  }

  function handleRejectId(account, notes) {
    return runAction(
      () => client.rpc('review_resident_verification', {
        target_user_id: account.user_id,
        decision: 'rejected',
        notes,
      }),
      `${account.full_name}'s Barangay ID rejected.`,
    );
  }

  return (
    <div className="portal-shell">
      <a className="skip-link" href="#admin-content">Skip to content</a>
      <aside className="sidebar" aria-label="Admin navigation">
        <div className="sidebar-brand">
          <BrandMark size={40} />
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
              {item.label}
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
          <span className="muted">Barangay 10 · Platform Control & Performance</span>
          <button
            type="button"
            className="quiet compact"
            disabled={busy}
            onClick={() => { setNotice(''); setError(''); setRefreshKey(v => v + 1); }}
          >
            Refresh
          </button>
        </div>

        {(notice || error) && (
          <div className="toast-stack" aria-live="polite">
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
