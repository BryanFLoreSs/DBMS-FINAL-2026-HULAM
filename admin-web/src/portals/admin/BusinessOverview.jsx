import React, { useCallback, useEffect, useState } from 'react';
import { formatPercent } from '../../lib/admin_helpers.js';
import { peso } from '../../lib/formatters.js';
import { reportWebError, trackWebTiming } from '../../lib/telemetry.js';
import { Badge } from '../../components/SharedUi.jsx';
import { FunnelBar, HorizontalBarChart, TrendChart } from '../../components/Charts.jsx';

const RANGES = [
  { days: 7, label: '7 days' },
  { days: 30, label: '30 days' },
  { days: 90, label: '90 days' },
  { days: 0, label: 'All time' },
];

export function BusinessOverview({ client, refreshKey, onError }) {
  const [rangeDays, setRangeDays] = useState(30);
  const [trendMetric, setTrendMetric] = useState('service_fees');
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);

  const loadAnalytics = useCallback(async () => {
    const start = performance.now();
    setLoading(true);
    try {
      const { data: res, error } = await client.rpc('admin_business_analytics', {
        range_days: rangeDays,
      });
      if (error) throw error;
      setData(res);
      trackWebTiming(client, 'web_admin', 'admin_business_analytics', performance.now() - start, {
        rangeDays,
      });
    } catch (problem) {
      onError?.(problem?.message || 'Could not load business analytics.');
      reportWebError(client, 'web_admin', 'admin_business_analytics', problem);
    } finally {
      setLoading(false);
    }
  }, [client, rangeDays, onError]);

  useEffect(() => {
    loadAnalytics();
  }, [loadAnalytics, refreshKey]);

  const rev = data?.revenue || {};
  const funnel = data?.funnel || {};
  const market = data?.marketplace || {};
  const risk = data?.risk_and_trust || {};
  const mods = data?.moderator_performance || [];

  const totalRequests = Number(market.borrow_requests || 0) + Number(market.rent_requests || 0);
  const approvalRate = formatPercent(market.requests_approved, totalRequests);
  const overdueRate = formatPercent(risk.overdue_count, risk.released_count);

  return (
    <section aria-label="Business Performance Overview" className="analytics-stack">
      <div className="section-head">
        <div>
          <h2>Business Performance</h2>
          <p className="muted">Revenue, marketplace demand, resident funnel, and team throughput.</p>
        </div>
        <div className="segmented" role="group" aria-label="Analytics time range">
          {RANGES.map(item => (
            <button
              key={item.days}
              type="button"
              aria-pressed={rangeDays === item.days}
              disabled={loading}
              onClick={() => setRangeDays(item.days)}
            >
              {item.label}
            </button>
          ))}
        </div>
      </div>

      {loading && !data ? (
        <div className="empty-card"><span className="spinner" aria-hidden="true" /> Loading business metrics…</div>
      ) : (
        <>
          <div className="kpi-grid">
            <article className="kpi-card">
              <span className="kpi-label">Collected Service Fees (5%)</span>
              <strong className="kpi-value">{peso.format(Number(rev.collected_service_fees || 0))}</strong>
              <span className="muted kpi-sub">Pending: {peso.format(Number(rev.pending_service_fees || 0))}</span>
            </article>
            <article className="kpi-card">
              <span className="kpi-label">Paid Rental Volume (GMV)</span>
              <strong className="kpi-value">{peso.format(Number(rev.paid_rental_gmv || 0))}</strong>
              <span className="muted kpi-sub">{rev.paid_transaction_count || 0} paid bookings</span>
            </article>
            <article className="kpi-card">
              <span className="kpi-label">Active Deposits Held</span>
              <strong className="kpi-value">{peso.format(Number(rev.active_deposits_held || 0))}</strong>
              <span className="muted kpi-sub">Settled in period: {peso.format(Number(rev.total_deposits_settled || 0))}</span>
            </article>
            <article className="kpi-card">
              <span className="kpi-label">Overdue Risk & Trust</span>
              <strong className="kpi-value">{risk.overdue_count || 0} overdue</strong>
              <span className="muted kpi-sub">
                {overdueRate} of {risk.released_count || 0} active · ★ {Number(risk.avg_borrower_rating || 0).toFixed(2)} ({risk.total_ratings || 0})
              </span>
            </article>
          </div>

          <div className="analytics-grid">
            <article className="chart-card span-2">
              <div className="chart-head">
                <div>
                  <h3>Revenue & Booking Trend</h3>
                  <p className="muted">Daily paid activity in Asia/Manila time.</p>
                </div>
                <div className="segmented" role="group" aria-label="Trend metric">
                  <button type="button" aria-pressed={trendMetric === 'service_fees'} onClick={() => setTrendMetric('service_fees')}>
                    Service Fees
                  </button>
                  <button type="button" aria-pressed={trendMetric === 'rental_gmv'} onClick={() => setTrendMetric('rental_gmv')}>
                    Rental GMV
                  </button>
                  <button type="button" aria-pressed={trendMetric === 'booking_count'} onClick={() => setTrendMetric('booking_count')}>
                    Bookings
                  </button>
                </div>
              </div>
              <TrendChart
                points={rev.trend || []}
                valueKey={trendMetric}
                label="Daily revenue and booking trend"
                formatValue={v => (trendMetric === 'booking_count' ? `${v} bookings` : peso.format(Number(v || 0)))}
              />
            </article>

            <article className="chart-card">
              <div className="chart-head">
                <div>
                  <h3>Resident Funnel</h3>
                  <p className="muted">Live signup-to-participation snapshots.</p>
                </div>
              </div>
              <FunnelBar
                steps={[
                  { label: 'Registered Residents', count: funnel.total_residents || 0 },
                  {
                    label: 'Barangay ID Verified',
                    count: funnel.id_verified || 0,
                    note: `${funnel.id_pending || 0} pending`,
                    tone: 'good',
                  },
                  { label: 'Active Equipment Owners', count: funnel.active_owners || 0, tone: 'info' },
                  { label: 'Active Borrowers / Renters', count: funnel.active_borrowers || 0, tone: 'info' },
                ]}
              />
            </article>

            <article className="chart-card">
              <div className="chart-head">
                <div>
                  <h3>Request Mix & Conversion</h3>
                  <p className="muted">{totalRequests} requests · {approvalRate} approved</p>
                </div>
              </div>
              <HorizontalBarChart
                items={[
                  { id: 'rent', label: 'Paid Rental Requests', value: market.rent_requests || 0, display: `${market.rent_requests || 0}` },
                  { id: 'borrow', label: 'Free Borrow Requests', value: market.borrow_requests || 0, display: `${market.borrow_requests || 0}` },
                  { id: 'approved', label: 'Approved', value: market.requests_approved || 0, display: `${market.requests_approved || 0}` },
                  { id: 'declined', label: 'Declined / Cancelled', value: Number(market.requests_declined || 0) + Number(market.requests_cancelled || 0), display: `${Number(market.requests_declined || 0) + Number(market.requests_cancelled || 0)}` },
                ]}
              />
            </article>

            <article className="chart-card">
              <div className="chart-head">
                <div>
                  <h3>Category Demand</h3>
                  <p className="muted">Listings, requests, and paid GMV by category.</p>
                </div>
              </div>
              <HorizontalBarChart
                emptyText="No category activity yet."
                items={(market.by_category || []).slice(0, 8).map(cat => ({
                  id: cat.category_id,
                  label: cat.category_name,
                  value: Number(cat.request_count || 0) || Number(cat.listing_count || 0),
                  display: `${cat.request_count} req · ${peso.format(Number(cat.rental_gmv || 0))}`,
                  subtext: `${cat.listing_count} listings`,
                }))}
              />
            </article>

            <article className="chart-card">
              <div className="chart-head">
                <div>
                  <h3>Top Equipment Owners</h3>
                  <p className="muted">Ranked by paid rental volume and completed handovers.</p>
                </div>
              </div>
              {(market.top_owners || []).length === 0 ? (
                <p className="muted chart-empty">No owner activity yet.</p>
              ) : (
                <div className="mini-table-wrap">
                  <table className="mini-table">
                    <thead>
                      <tr>
                        <th>Owner</th>
                        <th>Listings</th>
                        <th>Returned</th>
                        <th>GMV</th>
                      </tr>
                    </thead>
                    <tbody>
                      {(market.top_owners || []).map(owner => (
                        <tr key={owner.user_id}>
                          <td><strong>{owner.full_name}</strong></td>
                          <td>{owner.listing_count}</td>
                          <td>{owner.completed_count}</td>
                          <td>{peso.format(Number(owner.rental_gmv || 0))}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </article>
          </div>

          <article className="chart-card">
            <div className="chart-head">
              <div>
                <h3>Team & Moderator Performance</h3>
                <p className="muted">Listings moderated, Barangay IDs verified, and average first-review turnaround.</p>
              </div>
            </div>
            {mods.length === 0 ? (
              <p className="muted chart-empty">No moderator or admin activity recorded in this window.</p>
            ) : (
              <div className="mini-table-wrap">
                <table className="mini-table">
                  <thead>
                    <tr>
                      <th>Staff Member</th>
                      <th>Role</th>
                      <th>Listings Approved</th>
                      <th>Listings Rejected</th>
                      <th>IDs Verified</th>
                      <th>Avg Turnaround</th>
                    </tr>
                  </thead>
                  <tbody>
                    {mods.map(member => (
                      <tr key={member.user_id}>
                        <td><strong>{member.full_name}</strong></td>
                        <td><Badge value={member.account_role} /></td>
                        <td>{member.listings_approved}</td>
                        <td>{member.listings_rejected}</td>
                        <td>{member.ids_verified}</td>
                        <td>{member.avg_review_hours == null ? '—' : `${member.avg_review_hours}h`}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </article>
        </>
      )}
    </section>
  );
}
