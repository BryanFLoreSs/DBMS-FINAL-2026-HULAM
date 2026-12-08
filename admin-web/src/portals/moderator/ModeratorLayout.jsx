import React, { useCallback, useEffect, useState } from 'react';
import {
  canAccessAdminPortal,
  canReviewResidentId,
  filterWatchlist,
  reviewOf,
} from '../../lib/admin_helpers.js';
import { sendNotificationEmail } from '../../lib/notifications.js';
import { reportWebError, trackWebTiming } from '../../lib/telemetry.js';
import { BrandMark, ConfirmDialog, StatusAlert } from '../../components/SharedUi.jsx';
import { NotificationBell } from '../../components/NotificationBell.jsx';
import { ResidentIdPreviewModal } from '../../components/ResidentIdPreviewModal.jsx';
import { ListingQueueView } from './ListingQueueView.jsx';
import { IdQueueView } from './IdQueueView.jsx';
import { WatchlistView } from './WatchlistView.jsx';

export default function ModeratorLayout({
  client,
  administrator,
  section,
  onNavigate,
  onSignOut,
}) {
  const [listings, setListings] = useState([]);
  const [categoryNames, setCategoryNames] = useState({});
  const [idQueue, setIdQueue] = useState([]);
  const [watchlist, setWatchlist] = useState([]);
  const [busy, setBusy] = useState(false);
  const [refreshKey, setRefreshKey] = useState(0);
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');
  const [confirmDialog, setConfirmDialog] = useState(null);
  const [idPreview, setIdPreview] = useState(null);

  const isSystemAdmin = canAccessAdminPortal(administrator.account_role);

  const loadAll = useCallback(async () => {
    const start = performance.now();
    setBusy(true);
    setError('');
    try {
      const [listingsRes, categoriesRes, idRes, watchRes] = await Promise.all([
        client
          .from('equipment_listings')
          .select('listing_id, item_name, description, offer_type, rental_rate, rate_unit, listing_status, category_id, owner:user_accounts!owner_id(full_name), listing_reviews(review_id, review_outcome, notes, reviewed_at)')
          .order('listing_id', { ascending: false })
          .limit(200),
        client.from('equipment_categories').select('category_id, category_name'),
        client.rpc('moderator_list_verification_queue', { page_limit: 200, page_offset: 0 }),
        client.rpc('moderator_list_watchlist', { page_limit: 200, page_offset: 0 }),
      ]);

      if (listingsRes.error) throw listingsRes.error;
      if (categoriesRes.error) throw categoriesRes.error;
      if (idRes.error) throw idRes.error;
      if (watchRes.error) throw watchRes.error;

      const sortedListings = (listingsRes.data || []).map(row => ({
        ...row,
        listing_reviews: [...(row.listing_reviews || [])].sort(
          (a, b) => new Date(b.reviewed_at) - new Date(a.reviewed_at) || b.review_id - a.review_id,
        ),
      }));

      setListings(sortedListings);
      setCategoryNames(
        Object.fromEntries((categoriesRes.data || []).map(c => [c.category_id, c.category_name])),
      );
      setIdQueue(idRes.data || []);
      setWatchlist(watchRes.data || []);

      trackWebTiming(client, 'web_moderator', '/moderator/queues', performance.now() - start);
    } catch (problem) {
      setError(problem?.message || 'Could not load moderation queues.');
      reportWebError(client, 'web_moderator', 'moderator_load', problem);
    } finally {
      setBusy(false);
    }
  }, [client]);

  useEffect(() => {
    loadAll();
  }, [loadAll, refreshKey]);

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
      reportWebError(client, 'web_moderator', 'moderator_action', problem);
      return false;
    } finally {
      setBusy(false);
    }
  }

  function handleSubmitReview(listing, outcome, notes) {
    return runAction(
      () => client.from('listing_reviews').insert({
        listing_id: listing.listing_id,
        administrator_id: administrator.user_id,
        review_outcome: outcome,
        notes: notes || null,
      }),
      outcome === 'approved'
        ? `${listing.item_name} approved.`
        : `${listing.item_name} rejected.`,
    );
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

  function handleVerifyDirect(account) {
    setConfirmDialog({
      title: `Verify ${account.full_name}'s Barangay ID?`,
      message: `Confirm ${account.full_name} as a verified Barangay 10 resident so they can list and borrow equipment.`,
      confirmLabel: 'Verify ID',
      tone: 'primary',
      onConfirm: async () => {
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
      },
    });
  }

  async function handleVerifyFromModal(account) {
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

  async function handleRejectFromModal(account, notes) {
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

  const pendingListings = listings.filter(r => reviewOf(r) === 'pending').length;
  const pendingIds = idQueue.filter(r => r.verification_status === 'pending').length;
  const overdueCount = filterWatchlist(watchlist, 'overdue').length;

  return (
    <div className="moderator-shell">
      <a className="skip-link" href="#mod-content">Skip to queue</a>
      <header className="topbar mod-topbar">
        <div className="brand">
          <BrandMark size={42} />
          <div>
            <h1>HULAM Moderator</h1>
            <p>{administrator.full_name} · {isSystemAdmin ? 'System Admin (Queue View)' : 'Operations Moderator'}</p>
          </div>
        </div>
        <div className="topbar-actions">
          <NotificationBell
            client={client}
            refreshKey={refreshKey}
            onNavigate={onNavigate}
          />
          {isSystemAdmin && (
            <button type="button" className="quiet" onClick={() => onNavigate('/admin/overview')}>
              ← Admin Portal
            </button>
          )}
          <button type="button" className="quiet" onClick={() => setRefreshKey(v => v + 1)} disabled={busy}>
            Refresh
          </button>
          <button type="button" onClick={onSignOut} disabled={busy}>Sign out</button>
        </div>
      </header>

      <nav className="mod-tabs" aria-label="Moderator queues">
        <button
          type="button"
          aria-current={section === 'listings' ? 'page' : undefined}
          onClick={() => onNavigate('/moderator/listings')}
        >
          Listing Queue {pendingListings > 0 && <span className="pill-count">{pendingListings}</span>}
        </button>
        <button
          type="button"
          aria-current={section === 'ids' ? 'page' : undefined}
          onClick={() => onNavigate('/moderator/ids')}
        >
          ID Verification {pendingIds > 0 && <span className="pill-count">{pendingIds}</span>}
        </button>
        <button
          type="button"
          aria-current={section === 'watchlist' ? 'page' : undefined}
          onClick={() => onNavigate('/moderator/watchlist')}
        >
          Handover Watchlist {overdueCount > 0 && <span className="pill-count danger">{overdueCount}</span>}
        </button>
      </nav>

      {(notice || error) && (
        <div className="toast-stack" aria-live="polite">
          {notice && <StatusAlert kind="notice" onDismiss={() => setNotice('')}>{notice}</StatusAlert>}
          {error && <StatusAlert kind="error" onDismiss={() => setError('')}>{error}</StatusAlert>}
        </div>
      )}

      <main id="mod-content" className="mod-main">
        {section === 'listings' && (
          <ListingQueueView
            client={client}
            rows={listings}
            categoryNames={categoryNames}
            busy={busy}
            refreshKey={refreshKey}
            onSubmitReview={handleSubmitReview}
          />
        )}
        {section === 'ids' && (
          <IdQueueView
            rows={idQueue}
            role={administrator.account_role}
            busy={busy}
            onInspectId={loadIdPreview}
            onVerifyDirect={handleVerifyDirect}
          />
        )}
        {section === 'watchlist' && (
          <WatchlistView rows={watchlist} busy={busy} />
        )}
      </main>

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
        canDecide={
          idPreview
            ? canReviewResidentId(administrator.account_role, idPreview.account.verification_status)
            : false
        }
        onRetry={() => idPreview?.account && loadIdPreview(idPreview.account)}
        onClose={() => setIdPreview(null)}
        onVerify={handleVerifyFromModal}
        onReject={handleRejectFromModal}
      />
    </div>
  );
}
