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

export function filterTransactions(rows, filter) {
  if (filter === 'attention') {
    return rows.filter(row => row.transaction_status !== 'returned');
  }
  if (filter === 'completed') {
    return rows.filter(row => row.transaction_status === 'returned');
  }
  return rows;
}

export function csvEscape(value) {
  const raw = value == null ? '' : String(value);
  const safe = /^[=+\-@\t\r]/.test(raw) ? `'${raw}` : raw;
  if (/[",\n\r]/.test(safe)) {
    return `"${safe.replace(/"/g, '""')}"`;
  }
  return safe;
}

export function buildTransactionsCsv(rows) {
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
    ];
    lines.push(cells.map(csvEscape).join(','));
  }
  return `${lines.join('\r\n')}\r\n`;
}
