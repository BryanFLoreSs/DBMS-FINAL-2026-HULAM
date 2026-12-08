import React, { useState } from 'react';
import {
  filterWatchlist,
  isTransactionOverdue,
  paginateRows,
  searchWatchlist,
} from '../../lib/admin_helpers.js';
import { dateRange, manila } from '../../lib/formatters.js';
import { Badge, PaginationBar, SearchBar } from '../../components/SharedUi.jsx';

const PAGE_SIZE = 25;

export function WatchlistView({ rows, busy }) {
  const [filter, setFilter] = useState('attention');
  const [query, setQuery] = useState('');
  const [page, setPage] = useState(0);

  const now = new Date();
  const attentionCount = filterWatchlist(rows, 'attention', now).length;
  const overdueCount = filterWatchlist(rows, 'overdue', now).length;
  const unpaidCount = filterWatchlist(rows, 'unpaid', now).length;
  const completedCount = filterWatchlist(rows, 'completed', now).length;

  const filtered = searchWatchlist(filterWatchlist(rows, filter, now), query);
  const { items, page: currentPage, totalPages, hasNext } = paginateRows(filtered, page, PAGE_SIZE);

  return (
    <section aria-label="Operational Handover Watchlist">
      <div className="row">
        <div className="segmented" role="group" aria-label="Filter watchlist">
          <button aria-pressed={filter === 'attention'} onClick={() => { setFilter('attention'); setPage(0); }}>
            Needs attention ({attentionCount})
          </button>
          <button aria-pressed={filter === 'overdue'} onClick={() => { setFilter('overdue'); setPage(0); }}>
            Overdue ({overdueCount})
          </button>
          <button aria-pressed={filter === 'unpaid'} onClick={() => { setFilter('unpaid'); setPage(0); }}>
            Unpaid ({unpaidCount})
          </button>
          <button aria-pressed={filter === 'completed'} onClick={() => { setFilter('completed'); setPage(0); }}>
            Returned ({completedCount})
          </button>
          <button aria-pressed={filter === 'all'} onClick={() => { setFilter('all'); setPage(0); }}>
            All ({rows.length})
          </button>
        </div>
      </div>

      <SearchBar
        label="Search watchlist"
        placeholder="Search #ref, equipment, borrower, or owner…"
        value={query}
        onChange={next => { setQuery(next); setPage(0); }}
        resultCount={filtered.length}
        totalCount={rows.length}
      />

      {items.length === 0 ? (
        <div className="empty-card">
          <p className="muted">
            {query.trim()
              ? `No handovers match "${query.trim()}".`
              : filter === 'overdue'
                ? 'No overdue handovers right now.'
                : 'No matching handovers.'}
          </p>
        </div>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Equipment & Booking</th>
                <th>Borrower & Owner</th>
                <th>Handover Status</th>
                <th>Due / Return</th>
              </tr>
            </thead>
            <tbody>
              {items.map(row => {
                const overdue = isTransactionOverdue(row, now);
                return (
                  <tr key={row.transaction_id} className={overdue ? 'row-overdue' : undefined}>
                    <td>
                      <div className="cell-title">
                        <strong>{row.item_name}</strong>
                        <span className="muted">#{row.transaction_id}</span>
                      </div>
                      <div className="muted">
                        {row.request_type === 'rent' ? 'Rental' : 'Borrow'} · {dateRange(row.requested_start_date, row.requested_end_date)}
                      </div>
                    </td>
                    <td>
                      <div>Borrower: {row.borrower_name}</div>
                      <div className="muted">Owner: {row.owner_name}</div>
                    </td>
                    <td>
                      <div className="badge-stack">
                        <Badge value={overdue ? 'overdue' : row.transaction_status} />
                        <Badge value={row.payment_status || 'unpaid'} />
                      </div>
                    </td>
                    <td>
                      <div>Due: {manila(row.return_due_at)}</div>
                      {row.returned_at && <div className="muted">Returned: {manila(row.returned_at)}</div>}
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
