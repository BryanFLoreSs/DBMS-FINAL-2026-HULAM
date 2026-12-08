import React, { useCallback, useEffect, useState } from 'react';
import { manila } from '../../lib/formatters.js';
import { reportWebError } from '../../lib/telemetry.js';

// Open account deletion requests from residents (Profile → Delete my account).
// Approving deletes an account with no history, or deactivates one with
// listings or bookings; the database function decides which.
export function DeletionRequestsPanel({ client, refreshKey, busy, onRunAction, onConfirm, onError }) {
  const [rows, setRows] = useState([]);

  const load = useCallback(async () => {
    try {
      const { data, error } = await client.rpc('admin_list_account_deletion_requests');
      if (error) throw error;
      setRows((data || []).filter(row => row.status === 'pending'));
    } catch (problem) {
      // PGRST202: the migration is not applied yet; hide the panel quietly.
      if (problem?.code !== 'PGRST202') {
        onError?.(problem?.message || 'Could not load account deletion requests.');
      }
      reportWebError(client, 'web_admin', 'admin_list_account_deletion_requests', problem);
    }
  }, [client, onError]);

  useEffect(() => {
    load();
  }, [load, refreshKey]);

  if (rows.length === 0) return null;

  function resolve(row, approve) {
    const hasHistory = (row.listing_count || 0) + (row.request_count || 0) > 0;
    onConfirm({
      title: approve
        ? `${hasHistory ? 'Deactivate' : 'Delete'} ${row.requester_name}'s account?`
        : `Decline ${row.requester_name}'s request?`,
      message: approve
        ? hasHistory
          ? 'This account has listings or bookings, so it will be deactivated instead of deleted. Booking records stay for other residents.'
          : 'This permanently deletes the account, and its sign-in. This cannot be undone.'
        : 'The resident will get a notification that their request was declined.',
      confirmLabel: approve ? (hasHistory ? 'Deactivate account' : 'Delete account') : 'Decline request',
      tone: approve ? 'danger' : 'primary',
      onConfirm: () => onRunAction(
        () => client.rpc('admin_resolve_account_deletion_request', {
          p_request_id: row.request_id,
          p_approve: approve,
          p_notes: null,
        }),
        approve
          ? `${row.requester_name}'s account was ${hasHistory ? 'deactivated' : 'deleted'}.`
          : `${row.requester_name}'s deletion request was declined.`,
      ),
    });
  }

  return (
    <div className="table-wrap" role="region" aria-label="Account deletion requests">
      <table>
        <caption className="cell-title">Account deletion requests ({rows.length})</caption>
        <thead>
          <tr>
            <th>Resident</th>
            <th>Reason</th>
            <th>Activity</th>
            <th className="col-actions">Actions</th>
          </tr>
        </thead>
        <tbody>
          {rows.map(row => (
            <tr key={row.request_id}>
              <td>
                <div className="cell-title">
                  <strong>{row.requester_name}</strong>
                  <span className="muted">#{row.user_id}</span>
                </div>
                <div className="muted">{row.email}</div>
                <div className="muted">Requested {manila(row.requested_at)}</div>
              </td>
              <td className="muted">{row.reason || 'No reason given'}</td>
              <td className="muted">
                {row.listing_count || 0} listings · {row.request_count || 0} requests
              </td>
              <td className="col-actions">
                <div className="actions">
                  <button type="button" className="quiet compact" disabled={busy} onClick={() => resolve(row, false)}>
                    Decline
                  </button>
                  <button type="button" className="danger compact" disabled={busy} onClick={() => resolve(row, true)}>
                    Approve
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
