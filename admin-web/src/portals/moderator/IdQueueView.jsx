import React, { useState } from 'react';
import {
  canReviewResidentId,
  paginateRows,
  searchAccounts,
} from '../../lib/admin_helpers.js';
import { manila } from '../../lib/formatters.js';
import { Badge, PaginationBar, SearchBar } from '../../components/SharedUi.jsx';

const PAGE_SIZE = 20;

export function IdQueueView({
  rows,
  role,
  busy,
  onInspectId,
  onVerifyDirect,
}) {
  const [filter, setFilter] = useState('pending');
  const [query, setQuery] = useState('');
  const [page, setPage] = useState(0);

  const pendingCount = rows.filter(r => r.verification_status === 'pending').length;
  const rejectedCount = rows.filter(r => r.verification_status === 'rejected').length;
  const verifiedCount = rows.filter(r => r.verification_status === 'verified').length;

  const byStatus = filter === 'all' ? rows : rows.filter(r => r.verification_status === filter);
  const filtered = searchAccounts(byStatus, query);
  const { items, page: currentPage, totalPages, hasNext } = paginateRows(filtered, page, PAGE_SIZE);

  return (
    <section aria-label="Barangay ID Verification Queue">
      <div className="row">
        <div className="segmented" role="group" aria-label="Filter resident verifications">
          <button aria-pressed={filter === 'pending'} onClick={() => { setFilter('pending'); setPage(0); }}>
            Pending ID ({pendingCount})
          </button>
          <button aria-pressed={filter === 'rejected'} onClick={() => { setFilter('rejected'); setPage(0); }}>
            Rejected ({rejectedCount})
          </button>
          <button aria-pressed={filter === 'verified'} onClick={() => { setFilter('verified'); setPage(0); }}>
            Verified ({verifiedCount})
          </button>
          <button aria-pressed={filter === 'all'} onClick={() => { setFilter('all'); setPage(0); }}>
            All Residents ({rows.length})
          </button>
        </div>
      </div>

      <SearchBar
        label="Search resident verifications"
        placeholder="Search resident name, #ID, or notes…"
        value={query}
        onChange={next => { setQuery(next); setPage(0); }}
        resultCount={filtered.length}
        totalCount={rows.length}
      />

      {items.length === 0 ? (
        <div className="empty-card">
          <p className="muted">
            {query.trim()
              ? `No residents match "${query.trim()}".`
              : filter === 'pending'
                ? 'No Barangay IDs waiting for verification.'
                : 'No residents in this view.'}
          </p>
        </div>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Resident</th>
                <th>Registered</th>
                <th>ID Status</th>
                <th className="col-actions">Verification</th>
              </tr>
            </thead>
            <tbody>
              {items.map(account => {
                const vStatus = account.verification_status || 'pending';
                const vBadge = vStatus === 'verified' ? 'verified' : vStatus === 'rejected' ? 'rejected_id' : 'pending_id';
                const canDecide = canReviewResidentId(role, vStatus);
                return (
                  <tr key={account.user_id}>
                    <td>
                      <div className="cell-title">
                        <strong>{account.full_name}</strong>
                        <span className="muted">#{account.user_id}</span>
                      </div>
                      {account.verification_notes && (
                        <p className="muted review-note">Note: {account.verification_notes}</p>
                      )}
                    </td>
                    <td className="muted">{manila(account.registered_at)}</td>
                    <td>
                      <div className="badge-stack">
                        <Badge value={vBadge} />
                        {account.account_status !== 'active' && <Badge value="inactive" />}
                      </div>
                    </td>
                    <td className="col-actions">
                      <div className="actions">
                        {account.id_document_path ? (
                          <button
                            type="button"
                            className="primary compact"
                            disabled={busy}
                            onClick={() => onInspectId(account)}
                          >
                            {canDecide ? 'Inspect ID' : 'View ID'}
                          </button>
                        ) : (
                          <span className="muted">No ID uploaded</span>
                        )}
                        {canDecide && vStatus !== 'verified' && (
                          <button
                            type="button"
                            className="quiet compact"
                            disabled={busy}
                            onClick={() => onVerifyDirect(account)}
                          >
                            Verify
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
      )}

      <PaginationBar
        page={currentPage}
        totalPages={totalPages}
        hasNext={hasNext}
        totalItems={filtered.length}
        busy={busy}
        onPageChange={setPage}
      />
    </section>
  );
}
