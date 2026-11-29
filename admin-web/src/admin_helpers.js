const peso = new Intl.NumberFormat('en-PH', {
  style: 'currency',
  currency: 'PHP',
  maximumFractionDigits: 2,
});

export function canManageAccounts(role) {
  return role === 'administrator';
}

export function canReviewListings(role) {
  return role === 'administrator' || role === 'web_admin';
}

export function reviewOf(listing) {
  return listing?.listing_reviews?.[0]?.review_outcome || 'pending';
}

export function offerLabel(listing) {
  const rate =
    listing.rental_rate == null
      ? ''
      : `${peso.format(listing.rental_rate)}/${listing.rate_unit || 'day'}`;
  return (
    {
      borrow: 'Borrow',
      rent: `Rent · ${rate}`,
      both: `Borrow or rent · ${rate}`,
    }[listing.offer_type] || listing.offer_type
  );
}

export function filterAccounts(rows, filter) {
  if (filter === 'pending_id') {
    return rows.filter(row => row.verification_status === 'pending');
  }
  if (filter === 'web_admin') {
    return rows.filter(row => row.account_role === 'web_admin');
  }
  if (filter === 'active' || filter === 'inactive') {
    return rows.filter(row => row.account_status === filter);
  }
  return rows;
}

export function isTransactionOverdue(row, now = new Date()) {
  if (!row || row.transaction_status !== 'released' || !row.return_due_at) {
    return false;
  }
  const dueAt = new Date(row.return_due_at);
  if (Number.isNaN(dueAt.getTime())) return false;
  return dueAt < now;
}

export function filterTransactions(rows, filter, now = new Date()) {
  if (filter === 'attention') {
    return rows.filter(row => row.transaction_status !== 'returned');
  }
  if (filter === 'overdue') {
    return rows.filter(row => isTransactionOverdue(row, now));
  }
  if (filter === 'unpaid') {
    return rows.filter(
      row =>
        row.transaction_status !== 'returned' &&
        row.equipment_requests?.request_type === 'rent' &&
        (row.payment_status || 'unpaid') !== 'paid',
    );
  }
  if (filter === 'completed') {
    return rows.filter(row => row.transaction_status === 'returned');
  }
  return rows;
}

function matchesSearch(fields, query) {
  const normalized = String(query ?? '').trim().toLowerCase();
  if (!normalized) return true;
  const bareId = normalized.startsWith('#') ? normalized.slice(1) : normalized;
  return fields.some(value => {
    if (value == null) return false;
    const text = String(value).toLowerCase();
    return text.includes(normalized) || (bareId && text === bareId);
  });
}

export function searchAccounts(rows, query) {
  if (!String(query ?? '').trim()) return rows;
  return rows.filter(row =>
    matchesSearch(
      [
        row.full_name,
        row.user_id,
        row.user_id != null ? `#${row.user_id}` : '',
        row.account_role,
        row.verification_status,
        row.account_status,
        row.verification_notes,
      ],
      query,
    ),
  );
}

export function searchListings(rows, query, categoryNames = {}) {
  if (!String(query ?? '').trim()) return rows;
  return rows.filter(row =>
    matchesSearch(
      [
        row.item_name,
        row.description,
        row.owner?.full_name,
        categoryNames?.[row.category_id],
        row.listing_id,
        row.listing_id != null ? `#${row.listing_id}` : '',
        row.offer_type,
        reviewOf(row),
      ],
      query,
    ),
  );
}

export function searchTransactions(rows, query) {
  if (!String(query ?? '').trim()) return rows;
  return rows.filter(row => {
    const request = row.equipment_requests || {};
    const listing = request.equipment_listings || {};
    return matchesSearch(
      [
        row.transaction_id,
        row.transaction_id != null ? `#${row.transaction_id}` : '',
        listing.item_name,
        request.requester?.full_name,
        listing.owner?.full_name,
        row.payment_status,
        row.transaction_status,
      ],
      query,
    );
  });
}

export function csvEscape(value) {
  const raw = value == null ? '' : String(value);
  const safe = /^[=+\-@\t\r]/.test(raw) ? `'${raw}` : raw;
  if (/[",\n\r]/.test(safe)) {
    return `"${safe.replace(/"/g, '""')}"`;
  }
  return safe;
}

export function buildTransactionsCsv(rows, now = new Date()) {
  const header = [
    'Ref',
    'Equipment',
    'Type',
    'Borrower',
    'Owner',
    'Rental Fee (PHP)',
    'Maintainer Service Fee (PHP)',
    'Payment Status',
    'Transaction Status',
    'Return Due (ISO)',
    'Paid At (ISO)',
    'Overdue',
  ];
  const lines = [header.map(csvEscape).join(',')];
  for (const row of rows) {
    const request = row.equipment_requests || {};
    const listing = request.equipment_listings || {};
    const cells = [
      row.transaction_id ?? '',
      listing.item_name || 'Equipment',
      request.request_type === 'rent' ? 'Rental' : 'Borrowing',
      request.requester?.full_name || 'Borrower',
      listing.owner?.full_name || 'Owner',
      row.agreed_rental_fee == null ? '0.00' : Number(row.agreed_rental_fee).toFixed(2),
      Number(row.service_fee || 0).toFixed(2),
      row.payment_status || (request.request_type === 'rent' ? 'unpaid' : 'waived'),
      row.transaction_status || '',
      row.return_due_at || '',
      row.paid_at || '',
      isTransactionOverdue(row, now) ? 'Yes' : 'No',
    ];
    lines.push(cells.map(csvEscape).join(','));
  }
  return `${lines.join('\r\n')}\r\n`;
}
