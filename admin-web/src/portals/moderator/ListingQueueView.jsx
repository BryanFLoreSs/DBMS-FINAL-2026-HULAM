import React, { useState } from 'react';
import {
  filterListings,
  offerLabel,
  paginateRows,
  reviewOf,
  searchListings,
} from '../../lib/admin_helpers.js';
import { Badge, PaginationBar, SearchBar } from '../../components/SharedUi.jsx';
import { ListingPhotos } from '../../components/ListingPhotos.jsx';
import { ListingActions } from '../../components/ListingActions.jsx';

const PAGE_SIZE = 20;

export function ListingQueueView({
  client,
  rows,
  categoryNames,
  busy,
  refreshKey,
  onSubmitReview,
}) {
  const [filter, setFilter] = useState('pending');
  const [query, setQuery] = useState('');
  const [page, setPage] = useState(0);

  const pendingCount = rows.filter(r => reviewOf(r) === 'pending').length;
  const approvedCount = rows.filter(r => reviewOf(r) === 'approved').length;
  const rejectedCount = rows.filter(r => reviewOf(r) === 'rejected').length;

  const filtered = searchListings(filterListings(rows, filter), query, categoryNames);
  const { items, page: currentPage, totalPages, hasNext } = paginateRows(filtered, page, PAGE_SIZE);

  return (
    <section aria-label="Listing Review Queue">
      <div className="row">
        <div className="segmented" role="group" aria-label="Filter listings">
          <button aria-pressed={filter === 'pending'} onClick={() => { setFilter('pending'); setPage(0); }}>
            Needs review ({pendingCount})
          </button>
          <button aria-pressed={filter === 'approved'} onClick={() => { setFilter('approved'); setPage(0); }}>
            Approved ({approvedCount})
          </button>
          <button aria-pressed={filter === 'rejected'} onClick={() => { setFilter('rejected'); setPage(0); }}>
            Rejected ({rejectedCount})
          </button>
          <button aria-pressed={filter === 'all'} onClick={() => { setFilter('all'); setPage(0); }}>
            All ({rows.length})
          </button>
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

      {items.length === 0 ? (
        <div className="empty-card">
          <p className="muted">
            {query.trim()
              ? `No listings match "${query.trim()}".`
              : filter === 'pending'
                ? 'All caught up — no listings are waiting for review.'
                : 'No listings in this view.'}
          </p>
        </div>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Equipment & Photos</th>
                <th>Owner & Terms</th>
                <th>Status</th>
                <th className="col-actions">Moderation</th>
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
                        onSubmit={onSubmitReview}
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
