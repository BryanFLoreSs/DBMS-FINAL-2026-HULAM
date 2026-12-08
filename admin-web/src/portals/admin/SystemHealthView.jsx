import React, { useCallback, useEffect, useState } from 'react';
import { formatDurationMs } from '../../lib/admin_helpers.js';
import { manila } from '../../lib/formatters.js';
import { reportWebError, runLiveHealthProbes } from '../../lib/telemetry.js';
import { Badge } from '../../components/SharedUi.jsx';

const WINDOWS = [
  { hours: 24, label: 'Last 24h' },
  { hours: 168, label: 'Last 7d' },
];

const SOURCE_LABELS = {
  mobile_flutter: 'Flutter Mobile App',
  web_admin: 'Web Admin Portal',
  web_moderator: 'Web Moderator Portal',
};

export function SystemHealthView({ client, refreshKey, onNotice, onError, onConfirm }) {
  const [rangeHours, setRangeHours] = useState(24);
  const [sourceFilter, setSourceFilter] = useState('all');
  const [summary, setSummary] = useState(null);
  const [probes, setProbes] = useState([]);
  const [loading, setLoading] = useState(true);
  const [probing, setProbing] = useState(false);

  const loadHealth = useCallback(async () => {
    setLoading(true);
    try {
      const [healthRes, probeResults] = await Promise.all([
        client.rpc('admin_system_health_summary', { range_hours: rangeHours }),
        runLiveHealthProbes(client),
      ]);
      if (healthRes.error) throw healthRes.error;
      setSummary(healthRes.data);
      setProbes(probeResults);
    } catch (problem) {
      onError?.(problem?.message || 'Could not load system health metrics.');
      reportWebError(client, 'web_admin', 'admin_system_health_summary', problem);
    } finally {
      setLoading(false);
    }
  }, [client, rangeHours, onError]);

  useEffect(() => {
    loadHealth();
  }, [loadHealth, refreshKey]);

  async function handleRunProbes() {
    setProbing(true);
    try {
      const results = await runLiveHealthProbes(client);
      setProbes(results);
      onNotice?.('Live service probes completed.');
    } finally {
      setProbing(false);
    }
  }

  function handlePrune() {
    onConfirm?.({
      title: 'Prune telemetry older than 30 days?',
      message: 'This permanently removes app and web telemetry events older than 30 days to keep database usage lean.',
      confirmLabel: 'Prune old logs',
      tone: 'danger',
      onConfirm: async () => {
        const { data: deleted, error } = await client.rpc('admin_prune_telemetry', { keep_days: 30 });
        if (error) {
          onError?.(error.message || 'Could not prune telemetry.');
          return;
        }
        onNotice?.(`Pruned ${deleted || 0} telemetry events older than 30 days.`);
        loadHealth();
      },
    });
  }

  const dbCounts = summary?.db_counts || {};
  const bySource = summary?.telemetry_by_source || [];
  const paymongo = summary?.paymongo_health || {};
  const recentErrors = (summary?.recent_errors || []).filter(
    item => sourceFilter === 'all' || item.source === sourceFilter,
  );

  return (
    <section aria-label="System Health and Performance" className="analytics-stack">
      <div className="section-head">
        <div>
          <h2>System Health & Performance (APM)</h2>
          <p className="muted">Live Supabase service probes, Flutter & Web latency, errors, and PayMongo webhooks.</p>
        </div>
        <div className="topbar-actions">
          <div className="segmented" role="group" aria-label="Telemetry window">
            {WINDOWS.map(w => (
              <button
                key={w.hours}
                type="button"
                aria-pressed={rangeHours === w.hours}
                disabled={loading}
                onClick={() => setRangeHours(w.hours)}
              >
                {w.label}
              </button>
            ))}
          </div>
          <button type="button" className="quiet compact" disabled={probing || loading} onClick={handleRunProbes}>
            {probing ? 'Probing…' : 'Run probes'}
          </button>
          <button type="button" className="quiet compact" disabled={loading} onClick={handlePrune}>
            Prune &gt;30d logs
          </button>
        </div>
      </div>

      <div className="probe-grid">
        {probes.map(probe => (
          <article key={probe.label} className="probe-card">
            <div className="probe-top">
              <strong>{probe.label}</strong>
              <Badge value={probe.status} />
            </div>
            <div className="probe-latency">{formatDurationMs(probe.latencyMs)}</div>
            <p className="muted probe-detail">{probe.detail}</p>
          </article>
        ))}
      </div>

      <div className="analytics-grid">
        <article className="chart-card span-2">
          <div className="chart-head">
            <div>
              <h3>App & Web Telemetry by Client</h3>
              <p className="muted">Error count and p50 / p95 operation latency across Flutter mobile and web portals.</p>
            </div>
          </div>
          <div className="mini-table-wrap">
            <table className="mini-table">
              <thead>
                <tr>
                  <th>Client Source</th>
                  <th>Errors</th>
                  <th>Timing Samples</th>
                  <th>p50 Latency</th>
                  <th>p95 Latency</th>
                </tr>
              </thead>
              <tbody>
                {bySource.map(row => (
                  <tr key={row.source}>
                    <td><strong>{SOURCE_LABELS[row.source] || row.source}</strong></td>
                    <td>
                      <Badge value={Number(row.error_count || 0) > 0 ? 'failed' : 'healthy'}>
                        {row.error_count || 0} errors
                      </Badge>
                    </td>
                    <td>{row.timing_count || 0}</td>
                    <td>{formatDurationMs(row.p50_ms)}</td>
                    <td>{formatDurationMs(row.p95_ms)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </article>

        <article className="chart-card">
          <div className="chart-head">
            <div>
              <h3>PayMongo Webhook Health</h3>
              <p className="muted">Payment webhook outcomes in selected window.</p>
            </div>
          </div>
          <dl className="stat-list">
            <div><dt>Total events</dt><dd>{paymongo.total_events || 0}</dd></div>
            <div><dt>Paid / Succeeded</dt><dd>{paymongo.paid_events || 0}</dd></div>
            <div><dt>Failed / Expired</dt><dd>{paymongo.failed_events || 0}</dd></div>
            <div><dt>Latest webhook</dt><dd>{manila(paymongo.latest_event_at)}</dd></div>
          </dl>
        </article>

        <article className="chart-card">
          <div className="chart-head">
            <div>
              <h3>Database Footprint</h3>
              <p className="muted">Live row counts across core tables.</p>
            </div>
          </div>
          <dl className="stat-list">
            <div><dt>User accounts</dt><dd>{dbCounts.user_accounts ?? '—'}</dd></div>
            <div><dt>Equipment listings</dt><dd>{dbCounts.equipment_listings ?? '—'}</dd></div>
            <div><dt>Booking requests</dt><dd>{dbCounts.equipment_requests ?? '—'}</dd></div>
            <div><dt>Transactions</dt><dd>{dbCounts.equipment_transactions ?? '—'}</dd></div>
            <div><dt>Payment events</dt><dd>{dbCounts.payment_events ?? '—'}</dd></div>
            <div><dt>Telemetry events</dt><dd>{dbCounts.app_telemetry_events ?? '—'}</dd></div>
          </dl>
        </article>
      </div>

      <article className="chart-card">
        <div className="chart-head">
          <div>
            <h3>Recent Error Feed</h3>
            <p className="muted">Latest 50 runtime or API errors captured from mobile and web.</p>
          </div>
          <div className="segmented" role="group" aria-label="Filter errors by source">
            <button type="button" aria-pressed={sourceFilter === 'all'} onClick={() => setSourceFilter('all')}>All</button>
            <button type="button" aria-pressed={sourceFilter === 'mobile_flutter'} onClick={() => setSourceFilter('mobile_flutter')}>Mobile</button>
            <button type="button" aria-pressed={sourceFilter === 'web_admin'} onClick={() => setSourceFilter('web_admin')}>Web Admin</button>
            <button type="button" aria-pressed={sourceFilter === 'web_moderator'} onClick={() => setSourceFilter('web_moderator')}>Moderator</button>
          </div>
        </div>
        {recentErrors.length === 0 ? (
          <p className="muted chart-empty">No errors recorded in this window.</p>
        ) : (
          <div className="mini-table-wrap">
            <table className="mini-table">
              <thead>
                <tr>
                  <th>Time</th>
                  <th>Source</th>
                  <th>Operation</th>
                  <th>Code</th>
                  <th>Message</th>
                </tr>
              </thead>
              <tbody>
                {recentErrors.map(item => (
                  <tr key={item.event_id}>
                    <td className="muted">{manila(item.created_at)}</td>
                    <td><Badge value="info">{SOURCE_LABELS[item.source] || item.source}</Badge></td>
                    <td><code>{item.name}</code></td>
                    <td>{item.status_code || '—'}</td>
                    <td className="error-msg-cell">{item.error_message || '—'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </article>
    </section>
  );
}
