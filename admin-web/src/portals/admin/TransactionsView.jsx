import React, { useCallback, useEffect, useState } from 'react';
import {
  buildTransactionsCsv,
  filterTransactions,
  isTransactionOverdue,
  paginateRows,
  searchTransactions,
  summarizeTransactionsLedger,
} from '../../lib/admin_helpers.js';
import { dateRange, downloadCsvFile, manila, peso } from '../../lib/formatters.js';
import { reportWebError } from '../../lib/telemetry.js';
import { Badge, PaginationBar, SearchBar } from '../../components/SharedUi.jsx';
import { WithdrawalRequestsPanel } from './WithdrawalRequestsPanel.jsx';

const PAGE_SIZE = 25;

export function TransactionsView({ client, refreshKey, busy, onRunAction, onConfirm, onNotice, onError }) {
  const [subtab, setSubtab] = useState('ledger'); // 'ledger' | 'webhooks'
  const [rows, setRows] = useState([]);
  const [feeSummary, setFeeSummary] = useState(null);
  const [paymentEvents, setPaymentEvents] = useState([]);
  const [loading, setLoading] = useState(true);
  const [filter, setFilter] = useState('all');
  const [query, setQuery] = useState('');
  const [page, setPage] = useState(0);

  const loadData = useCallback(async () => {
    setLoading(true);
    try {
      const [txRes, feeRes, eventsRes] = await Promise.all([
        client
          .from('equipment_transactions')
          .select('transaction_id, request_id, request_type, released_at, return_due_at, returned_at, transaction_status, agreed_rental_fee, service_fee, deposit_amount, payment_method, payment_status, paid_at, deposit_confirmed_at, equipment_requests(request_type, requested_start_date, requested_end_date, requester:user_accounts!requester_id(full_name), equipment_listings(item_name, owner:user_accounts!owner_id(full_name)))')
          .order('transaction_id', { ascending: false })
          .limit(200),
        client.rpc('admin_service_fee_summary'),
        client
          .from('payment_events')
          .select('event_id, transaction_id, provider, external_event_id, event_type, amount_centavos, status, created_at')
          .order('created_at', { ascending: false })
          .limit(100),
      ]);

      if (txRes.error) throw txRes.error;
      if (feeRes.error) throw feeRes.error;
      if (eventsRes.error) throw eventsRes.error;

      setRows(txRes.data || []);
      setFeeSummary(feeRes.data?.[0] || null);
      setPaymentEvents(eventsRes.data || []);
    } catch (problem) {
      onError?.(problem?.message || 'Could not load transactions.');
      reportWebError(client, 'web_admin', 'admin_transactions_load', problem);
    } finally {
      setLoading(false);
    }
  }, [client, onError]);

  useEffect(() => {
    loadData();
  }, [loadData, refreshKey]);

  const now = new Date();
  const fallbackLedger = summarizeTransactionsLedger(rows, now);
  const summary = feeSummary
    ? {
        collectedServiceFees: Number(feeSummary.collected_service_fees || 0),
        pendingServiceFees: Number(feeSummary.pending_service_fees || 0),
        paidRentalVolume: Number(feeSummary.paid_rental_volume || 0),
        paidTransactionCount: Number(feeSummary.paid_transaction_count || 0),
      }
    : fallbackLedger;

  const attentionCount = filterTransactions(rows, 'attention', now).length;
  const overdueCount = filterTransactions(rows, 'overdue', now).length;
  const unpaidCount = filterTransactions(rows, 'unpaid', now).length;
  const completedCount = filterTransactions(rows, 'completed', now).length;

  const filtered = searchTransactions(filterTransactions(rows, filter, now), query);
  const { items, page: currentPage, totalPages, hasNext } = paginateRows(filtered, page, PAGE_SIZE);

  return (
    <section aria-label="Transactions and PayMongo Audit">
      <div className="section-head">
        <div>
          <h2>Transactions & Payments</h2>
          <p className="muted">Full financial ledger, 5% service fees, refundable deposits, and PayMongo webhook log.</p>
        </div>
        <div className="topbar-actions">
          <div className="segmented" role="group" aria-label="Transactions view mode">
            <button type="button" aria-pressed={subtab === 'ledger'} onClick={() => setSubtab('ledger')}>
              Ledger ({rows.length})
            </button>
            <button type="button" aria-pressed={subtab === 'webhooks'} onClick={() => setSubtab('webhooks')}>
              PayMongo Events ({paymentEvents.length})
            </button>
          </div>
          {subtab === 'ledger' && filtered.length > 0 && (
            <button
              type="button"
              className="quiet compact"
              disabled={busy || loading}
              onClick={() => {
                downloadCsvFile('hulam-transactions', buildTransactionsCsv(filtered, now));
                onNotice?.(`Exported ${filtered.length} transactions to CSV.`);
              }}
            >
              Export CSV
            </button>
          )}
        </div>
      </div>

      <WithdrawalRequestsPanel
        client={client}
        refreshKey={refreshKey}
        busy={busy}
        onRunAction={onRunAction}
        onConfirm={onConfirm}
        onError={onError}
      />

      <div className="kpi-grid">
        <article className="kpi-card">
          <span className="kpi-label">Collected Service Fees</span>
          <strong className="kpi-value">{peso.format(summary.collectedServiceFees)}</strong>
          <span className="muted kpi-sub">{summary.paidTransactionCount} paid transactions</span>
        </article>
        <article className="kpi-card">
          <span className="kpi-label">Pending Service Fees</span>
          <strong className="kpi-value">{peso.format(summary.pendingServiceFees)}</strong>
          <span className="muted kpi-sub">Awaiting settlement</span>
        </article>
        <article className="kpi-card">
          <span className="kpi-label">Paid Rental Volume</span>
          <strong className="kpi-value">{peso.format(summary.paidRentalVolume)}</strong>
          <span className="muted kpi-sub">Gross rental value</span>
        </article>
        <article className="kpi-card">
          <span className="kpi-label">Overdue Handovers</span>
          <strong className="kpi-value">{overdueCount}</strong>
          <span className="muted kpi-sub">{attentionCount} active total</span>
        </article>
      </div>

      {subtab === 'webhooks' ? (
        <div className="table-wrap" style={{ marginTop: 16 }}>
          {paymentEvents.length === 0 ? (
            <div className="empty-card"><p className="muted">No PayMongo webhook events recorded yet.</p></div>
          ) : (
            <table>
              <thead>
                <tr>
                  <th>Event ID</th>
                  <th>Tx #</th>
                  <th>Type</th>
                  <th>Amount</th>
                  <th>Status</th>
                  <th>Received</th>
                </tr>
              </thead>
              <tbody>
                {paymentEvents.map(ev => (
                  <tr key={ev.event_id}>
                    <td><code>{ev.external_event_id}</code></td>
                    <td>{ev.transaction_id ? `#${ev.transaction_id}` : '—'}</td>
                    <td>{ev.event_type}</td>
                    <td>{peso.format(Number(ev.amount_centavos || 0) / 100)}</td>
                    <td><Badge value={ev.status === 'paid' || ev.status === 'succeeded' ? 'paid' : ev.status === 'failed' ? 'failed' : 'pending'}>{ev.status}</Badge></td>
                    <td className="muted">{manila(ev.created_at)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      ) : (
        <>
          <div className="row" style={{ marginTop: 16 }}>
            <div className="segmented" role="group" aria-label="Filter transactions">
              <button aria-pressed={filter === 'all'} onClick={() => { setFilter('all'); setPage(0); }}>All ({rows.length})</button>
              <button aria-pressed={filter === 'attention'} onClick={() => { setFilter('attention'); setPage(0); }}>Needs attention ({attentionCount})</button>
              <button aria-pressed={filter === 'overdue'} onClick={() => { setFilter('overdue'); setPage(0); }}>Overdue ({overdueCount})</button>
              <button aria-pressed={filter === 'unpaid'} onClick={() => { setFilter('unpaid'); setPage(0); }}>Unpaid ({unpaidCount})</button>
              <button aria-pressed={filter === 'completed'} onClick={() => { setFilter('completed'); setPage(0); }}>Completed ({completedCount})</button>
            </div>
          </div>

          <SearchBar
            label="Search transactions"
            placeholder="Search #ref, equipment, borrower, or owner…"
            value={query}
            onChange={next => { setQuery(next); setPage(0); }}
            resultCount={filtered.length}
            totalCount={rows.length}
          />

          {loading && rows.length === 0 ? (
            <div className="empty-card"><span className="spinner" aria-hidden="true" /> Loading transactions…</div>
          ) : items.length === 0 ? (
            <div className="empty-card"><p className="muted">No matching transactions.</p></div>
          ) : (
            <div className="table-wrap">
              <table>
                <thead>
                  <tr>
                    <th>Equipment & Dates</th>
                    <th>Participants</th>
                    <th>Financials</th>
                    <th>Status & Due</th>
                  </tr>
                </thead>
                <tbody>
                  {items.map(row => {
                    const req = row.equipment_requests || {};
                    const listing = req.equipment_listings || {};
                    const overdue = isTransactionOverdue(row, now);
                    return (
                      <tr key={row.transaction_id} className={overdue ? 'row-overdue' : undefined}>
                        <td>
                          <div className="cell-title">
                            <strong>{listing.item_name || 'Equipment'}</strong>
                            <span className="muted">#{row.transaction_id}</span>
                          </div>
                          <div className="muted">
                            {req.request_type === 'rent' ? 'Rental' : 'Borrow'} · {dateRange(req.requested_start_date, req.requested_end_date)}
                          </div>
                        </td>
                        <td>
                          <div>Borrower: {req.requester?.full_name || 'Unknown'}</div>
                          <div className="muted">Owner: {listing.owner?.full_name || 'Unknown'}</div>
                        </td>
                        <td>
                          <div>Rental: {row.agreed_rental_fee != null ? peso.format(Number(row.agreed_rental_fee)) : '₱0.00'}</div>
                          <div className="muted">Service fee: {peso.format(Number(row.service_fee || 0))}</div>
                          <div className="muted">Deposit: {peso.format(Number(row.deposit_amount || 0))}</div>
                        </td>
                        <td>
                          <div className="badge-stack">
                            <Badge value={overdue ? 'overdue' : row.transaction_status} />
                            <Badge value={row.payment_status || 'unpaid'} />
                          </div>
                          <div className="muted">Due: {manila(row.return_due_at)}</div>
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
        </>
      )}
    </section>
  );
}
