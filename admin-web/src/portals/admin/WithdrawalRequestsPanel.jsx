import React, { useCallback, useEffect, useState } from 'react';
import { manila, peso } from '../../lib/formatters.js';
import { reportWebError } from '../../lib/telemetry.js';

// Open On-App Balance withdrawals from residents (Profile → Withdraw).
// The amount is already held from the resident's balance. Send it by hand in
// GCash/Maya, then mark it paid with the reference number. Rejecting returns
// the amount to the resident's balance.
export function WithdrawalRequestsPanel({ client, refreshKey, busy, onRunAction, onConfirm, onError }) {
  const [rows, setRows] = useState([]);
  const [refs, setRefs] = useState({});

  const load = useCallback(async () => {
    try {
      const { data, error } = await client.rpc('admin_list_wallet_withdrawals');
      if (error) throw error;
      setRows((data || []).filter(row => row.status === 'pending'));
    } catch (problem) {
      // PGRST202: the migration is not applied yet; hide the panel quietly.
      if (problem?.code !== 'PGRST202') {
        onError?.(problem?.message || 'Could not load withdrawal requests.');
      }
      reportWebError(client, 'web_admin', 'admin_list_wallet_withdrawals', problem);
    }
  }, [client, onError]);

  useEffect(() => {
    load();
  }, [load, refreshKey]);

  if (rows.length === 0) return null;

  const methodLabel = method => (method === 'maya' ? 'Maya' : 'GCash');

  function markPaid(row) {
    const reference = (refs[row.withdrawal_id] || '').trim();
    if (!reference) {
      onError?.(`Enter the ${methodLabel(row.payout_method)} reference number first.`);
      return;
    }
    onConfirm({
      title: `Mark ${peso.format(row.amount_php)} to ${row.resident_name} as sent?`,
      message: `Only confirm after the ${methodLabel(row.payout_method)} transfer to ${row.account_number} (${row.account_name}) went through. Reference: ${reference}.`,
      confirmLabel: 'Mark as sent',
      tone: 'primary',
      onConfirm: () => onRunAction(
        () => client.rpc('admin_resolve_wallet_withdrawal', {
          p_withdrawal_id: row.withdrawal_id,
          p_paid: true,
          p_reference: reference,
          p_notes: null,
        }),
        `Withdrawal for ${row.resident_name} marked as sent.`,
      ),
    });
  }

  function reject(row) {
    onConfirm({
      title: `Reject ${row.resident_name}'s withdrawal?`,
      message: `${peso.format(row.amount_php)} goes back to their On-App Balance and they are notified to check their payout details.`,
      confirmLabel: 'Reject withdrawal',
      tone: 'danger',
      onConfirm: () => onRunAction(
        () => client.rpc('admin_resolve_wallet_withdrawal', {
          p_withdrawal_id: row.withdrawal_id,
          p_paid: false,
          p_reference: null,
          p_notes: null,
        }),
        `Withdrawal for ${row.resident_name} rejected; amount returned to balance.`,
      ),
    });
  }

  return (
    <div className="table-wrap" role="region" aria-label="Withdrawal requests">
      <table>
        <caption className="cell-title">Withdrawal requests ({rows.length})</caption>
        <thead>
          <tr>
            <th>Resident</th>
            <th>Amount</th>
            <th>Send to</th>
            <th className="col-actions">Reference & actions</th>
          </tr>
        </thead>
        <tbody>
          {rows.map(row => (
            <tr key={row.withdrawal_id}>
              <td>
                <div className="cell-title">
                  <strong>{row.resident_name || 'Resident'}</strong>
                  <span className="muted">#{row.user_id}</span>
                </div>
                <div className="muted">Requested {manila(row.requested_at)}</div>
              </td>
              <td><strong>{peso.format(row.amount_php)}</strong></td>
              <td>
                <div>{methodLabel(row.payout_method)} · {row.account_number}</div>
                <div className="muted">{row.account_name}</div>
              </td>
              <td className="col-actions">
                <div className="actions">
                  <input
                    type="text"
                    aria-label={`Reference number for withdrawal #${row.withdrawal_id}`}
                    placeholder="Reference no."
                    maxLength={80}
                    value={refs[row.withdrawal_id] || ''}
                    disabled={busy}
                    onChange={event => setRefs(prev => ({ ...prev, [row.withdrawal_id]: event.target.value }))}
                  />
                  <button type="button" className="quiet compact" disabled={busy} onClick={() => reject(row)}>
                    Reject
                  </button>
                  <button type="button" className="compact" disabled={busy} onClick={() => markPaid(row)}>
                    Mark sent
                  </button>
                </div>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
