import React, { useCallback, useEffect, useState } from 'react';
import {
  buildListingsCsv,
  filterListings,
  offerLabel,
  paginateRows,
  reviewOf,
  searchListings,
} from '../../lib/admin_helpers.js';
import { downloadCsvFile } from '../../lib/formatters.js';
import { reportWebError } from '../../lib/telemetry.js';
import { Badge, PaginationBar, SearchBar } from '../../components/SharedUi.jsx';
import { ListingPhotos } from '../../components/ListingPhotos.jsx';
import { ListingActions } from '../../components/ListingActions.jsx';

const PAGE_SIZE = 20;

export function ListingsView({
  client,
  administrator,
  refreshKey,
  busy,
  onRunAction,
  onNotice,
  onError,
}) {
  const [rows, setRows] = useState([]);
  const [categoryNames, setCategoryNames] = useState({});
  const [loading, setLoading] = useState(true);
  const [filter, setFilter] = useState('pending');
  const [query, setQuery] = useState('');
  const [page, setPage] = useState(0);

  const loadListings = useCallback(async () => {
    setLoading(true);
    try {
      const [listingsRes, categoriesRes] = await Promise.all([
        client
          .from('equipment_listings')
          .select('listing_id, item_name, description, offer_type, rental_rate, rate_unit, listing_status, category_id, owner:user_accounts!owner_id(full_name), listing_reviews(review_id, review_outcome, notes, reviewed_at)')
          .order('listing_id', { ascending: false })
          .limit(200),
        client.from('equipment_categories').select('category_id, category_name'),
      ]);
      if (listingsRes.error) throw listingsRes.error;
      if (categoriesRes.error) throw categoriesRes.error;

      setRows((listingsRes.data || []).map(row => ({
        ...row,
        listing_reviews: [...(row.listing_reviews || [])].sort(
          (a, b) => new Date(b.reviewed_at) - new Date(a.reviewed_at) || b.review_id - a.review_id,
        ),
      })));
      setCategoryNames(
        Object.fromEntries((categoriesRes.data || []).map(c => [c.category_id, c.category_name])),
      );
    } catch (problem) {
      onError?.(problem?.message || 'Could not load equipment listings.');
      reportWebError(client, 'web_admin', 'admin_listings_load', problem);
    } finally {
      setLoading(false);
    }
  }, [client, onError]);

  useEffect(() => {
    loadListings();
  }, [loadListings, refreshKey]);

  const pendingCount = rows.filter(r => reviewOf(r) === 'pending').length;
  const approvedCount = rows.filter(r => reviewOf(r) === 'approved').length;
  const rejectedCount = rows.filter(r => reviewOf(r) === 'rejected').length;

  const filtered = searchListings(filterListings(rows, filter), query, categoryNames);
  const { items, page: currentPage, totalPages, hasNext } = paginateRows(filtered, page, PAGE_SIZE);

  function handleSubmitReview(listing, outcome, notes) {
    return onRunAction(
      () => client.from('listing_reviews').insert({
        listing_id: listing.listing_id,
        administrator_id: administrator.user_id,
        review_outcome: outcome,
        notes: notes || null,
      }),
      outcome === 'approved' ? `${listing.item_name} approved.` : `${listing.item_name} rejected.`,
    );
  }

  return (
    <section aria-label="Equipment Listings Oversight">
      <div className="section-head">
        <div>
          <h2>Listings</h2>
          <p className="muted">Review submitted equipment listings and monitor catalog quality.</p>
        </div>
        {filtered.length > 0 && (
          <button
            type="button"
            className="quiet compact"
            disabled={busy || loading}
            onClick={() => {
              downloadCsvFile('hulam-listings', buildListingsCsv(filtered, categoryNames));
              onNotice?.(`Exported ${filtered.length} listings to CSV.`);
            }}
          >
            Export CSV
          </button>
        )}
      </div>

      <div className="row">
        <div className="segmented" role="group" aria-label="Filter listings">
          <button aria-pressed={filter === 'pending'} onClick={() => { setFilter('pending'); setPage(0); }}>Needs review ({pendingCount})</button>
          <button aria-pressed={filter === 'approved'} onClick={() => { setFilter('approved'); setPage(0); }}>Approved ({approvedCount})</button>
          <button aria-pressed={filter === 'rejected'} onClick={() => { setFilter('rejected'); setPage(0); }}>Rejected ({rejectedCount})</button>
          <button aria-pressed={filter === 'all'} onClick={() => { setFilter('all'); setPage(0); }}>All ({rows.length})</button>
        </div>
      </div>

      <SearchBar
        label="Search listings"
        placeholder="Search equipment, owner, category, or #ID…"
        value={query}
        onChange={next => { setQuery(next); setPage(0); }}
        resultCount={filtered.length}
        totalCount={rows.length}
      />

      {loading && rows.length === 0 ? (
        <div className="empty-card"><span className="spinner" aria-hidden="true" /> Loading listings…</div>
      ) : items.length === 0 ? (
        <div className="empty-card"><p className="muted">No matching listings.</p></div>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Equipment & Photos</th>
                <th>Owner & Terms</th>
                <th>Review Status</th>
                <th className="col-actions">Actions</th>
              </tr>
            </thead>
            <tbody>
              {items.map(listing => {
                const review = listing.listing_reviews?.[0] || null;
                const status = reviewOf(listing);
                return (
                  <tr key={listing.listing_id}>
                    <td>
                      <div className="cell-title">
                        <strong>{listing.item_name}</strong>
                        <span className="muted">#{listing.listing_id}</span>
                      </div>
                      <p className="muted item-desc">{listing.description}</p>
                      <ListingPhotos
                        client={client}
                        listingId={listing.listing_id}
                        itemName={listing.item_name}
                        refreshKey={refreshKey}
                      />
                    </td>
                    <td>
                      <div>{listing.owner?.full_name || 'Unknown'}</div>
                      <div className="muted">{categoryNames[listing.category_id] || 'Uncategorized'}</div>
                      <div className="muted">{offerLabel(listing)}</div>
                    </td>
                    <td>
                      <div className="badge-stack">
                        <Badge value={status} />
                        {listing.listing_status !== 'active' && <Badge value="inactive">Hidden by owner</Badge>}
                      </div>
                      {review?.notes && <p className="muted review-note">Note: {review.notes}</p>}
                    </td>
                    <td className="col-actions">
                      <ListingActions
                        listing={listing}
                        review={review}
                        busy={busy}
                        onSubmit={handleSubmitReview}
                      />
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
