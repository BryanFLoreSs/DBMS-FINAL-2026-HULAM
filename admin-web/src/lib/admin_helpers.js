const peso = new Intl.NumberFormat('en-PH', {
  style: 'currency',
  currency: 'PHP',
  maximumFractionDigits: 2,
});

export function validateEmail(value) {
  const trimmed = String(value ?? '').trim();
  if (!trimmed) return 'Enter your email address.';
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(trimmed)) {
    return 'Enter a full email address, like name@example.com.';
  }
  return '';
}

export function validatePasswordReset(password, confirm) {
  const next = String(password ?? '');
  const repeated = String(confirm ?? '');
  const errors = { password: '', confirm: '' };
  if (!next) {
    errors.password = 'Enter a new password.';
  } else if (next.length < 8) {
    errors.password = 'Use at least 8 characters.';
  }
  if (!repeated) {
    errors.confirm = 'Confirm your new password.';
  } else if (next !== repeated) {
    errors.confirm = 'The passwords do not match.';
  }
  return errors;
}

export function paginateRows(rows, page, pageSize) {
  const safeSize = Math.max(1, Number(pageSize) || 25);
  const totalPages = Math.max(1, Math.ceil(rows.length / safeSize));
  const currentPage = Math.min(Math.max(0, Number(page) || 0), totalPages - 1);
  const start = currentPage * safeSize;
  return {
    items: rows.slice(start, start + safeSize),
    page: currentPage,
    totalPages,
    hasNext: rows.length > start + safeSize,
  };
}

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

export function filterListings(rows, filter) {
  if (filter === 'pending' || filter === 'approved' || filter === 'rejected') {
    return rows.filter(row => reviewOf(row) === filter);
  }
  return rows;
}

export function normalizeAdminPrefs(parsed) {
  if (!parsed || typeof parsed !== 'object') return {};
  return {
    section: ['accounts', 'listings', 'transactions'].includes(parsed.section)
      ? parsed.section
      : 'accounts',
    listingFilter: ['pending', 'approved', 'rejected', 'all'].includes(parsed.listingFilter)
      ? parsed.listingFilter
      : 'pending',
    accountFilter: ['all', 'pending_id', 'web_admin', 'active', 'inactive'].includes(parsed.accountFilter)
      ? parsed.accountFilter
      : 'all',
    txFilter: ['all', 'attention', 'overdue', 'unpaid', 'completed'].includes(parsed.txFilter)
      ? parsed.txFilter
      : 'all',
  };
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
        row.email,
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

export function canDeleteAccount(account) {
  return (
    Number(account?.listing_count || 0) === 0 &&
    Number(account?.request_count || 0) === 0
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

function roundCents(value) {
  return Math.round(value * 100) / 100;
}

export function summarizeTransactionsLedger(rows, now = new Date()) {
  let collectedServiceFees = 0;
  let pendingServiceFees = 0;
  let paidRentalVolume = 0;
  let totalRentalVolume = 0;
  let totalServiceFees = 0;
  let paidTransactionCount = 0;
  let unpaidRentalCount = 0;
  let overdueCount = 0;

  for (const row of rows) {
    const requestType = row.equipment_requests?.request_type;
    const paymentStatus = row.payment_status || (requestType === 'rent' ? 'unpaid' : 'waived');
    const rentalFee = Number(row.agreed_rental_fee || 0);
    const serviceFee = Number(row.service_fee || 0);

    totalRentalVolume += rentalFee;
    totalServiceFees += serviceFee;

    if (paymentStatus === 'paid') {
      paidTransactionCount += 1;
      paidRentalVolume += rentalFee;
      collectedServiceFees += serviceFee;
    } else if (requestType === 'rent') {
      unpaidRentalCount += 1;
      pendingServiceFees += serviceFee;
    }

    if (isTransactionOverdue(row, now)) {
      overdueCount += 1;
    }
  }

  return {
    count: rows.length,
    overdueCount,
    paidTransactionCount,
    unpaidRentalCount,
    collectedServiceFees: roundCents(collectedServiceFees),
    pendingServiceFees: roundCents(pendingServiceFees),
    paidRentalVolume: roundCents(paidRentalVolume),
    totalRentalVolume: roundCents(totalRentalVolume),
    totalServiceFees: roundCents(totalServiceFees),
  };
}

export function buildAccountsCsv(rows) {
  const header = [
    'User ID',
    'Full Name',
    'Role',
    'Account Status',
    'Barangay ID Status',
    'ID Notes',
  ];
  const lines = [header.map(csvEscape).join(',')];
  for (const row of rows) {
    const cells = [
      row.user_id ?? '',
      row.full_name || '',
      row.account_role || '',
      row.account_status || '',
      row.verification_status || 'verified',
      row.verification_notes || '',
    ];
    lines.push(cells.map(csvEscape).join(','));
  }
  return `${lines.join('\r\n')}\r\n`;
}

export function buildListingsCsv(rows, categoryNames = {}) {
  const header = [
    'Listing ID',
    'Equipment',
    'Owner',
    'Category',
    'Offer',
    'Listing Status',
    'Review Status',
    'Review Notes',
  ];
  const lines = [header.map(csvEscape).join(',')];
  for (const row of rows) {
    const cells = [
      row.listing_id ?? '',
      row.item_name || '',
      row.owner?.full_name || 'Unknown',
      categoryNames?.[row.category_id] || '',
      offerLabel(row),
      row.listing_status === 'active' ? 'Active' : 'Hidden by owner',
      reviewOf(row),
      row.listing_reviews?.[0]?.notes || '',
    ];
    lines.push(cells.map(csvEscape).join(','));
  }
  return `${lines.join('\r\n')}\r\n`;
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
    'Booking Dates',
    'Payment Method',
    'Deposit Confirmed (ISO)',
    'Released (ISO)',
    'Returned (ISO)',
  ];
  const lines = [header.map(csvEscape).join(',')];
  for (const row of rows) {
    const request = row.equipment_requests || {};
    const listing = request.equipment_listings || {};
    const start = request.requested_start_date;
    const end = request.requested_end_date;
    const bookingDates = start && end ? (start === end ? start : `${start} to ${end}`) : start || '';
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
      bookingDates,
      row.payment_method || (request.request_type === 'rent' ? 'paymongo' : ''),
      row.deposit_confirmed_at || '',
      row.released_at || '',
      row.returned_at || '',
    ];
    lines.push(cells.map(csvEscape).join(','));
  }
  return `${lines.join('\r\n')}\r\n`;
}

export function buildAccountConfirmConfig(kind, account) {
  const name = account?.full_name || 'this resident';
  if (kind === 'toggleStatus') {
    const deactivate = account?.account_status === 'active';
    return {
      title: deactivate ? `Deactivate ${name}?` : `Activate ${name}?`,
      message: deactivate
        ? `Deactivate ${name}? They will not be able to use HULAM until an administrator activates the account again.`
        : `Activate ${name}? They will be able to sign in and use HULAM again.`,
      confirmLabel: deactivate ? 'Deactivate account' : 'Activate account',
      tone: deactivate ? 'danger' : 'primary',
    };
  }
  if (kind === 'toggleWebAdmin') {
    const makeWebAdmin = account?.account_role !== 'web_admin';
    return {
      title: makeWebAdmin ? `Promote ${name} to Web Admin?` : `Revoke Web Admin from ${name}?`,
      message: makeWebAdmin
        ? `Promote ${name} to Web Admin? They will be able to review listings and view transactions in the web dashboard, without account management access.`
        : `Revoke Web Admin access from ${name}? They will return to a regular resident account.`,
      confirmLabel: makeWebAdmin ? 'Make Web Admin' : 'Revoke Web Admin',
      tone: makeWebAdmin ? 'primary' : 'danger',
    };
  }
  return {
    title: `Verify ${name}'s Barangay ID?`,
    message: `Confirm that ${name} is a verified Barangay 10 resident so they can list and borrow equipment.`,
    confirmLabel: 'Verify ID',
    tone: 'primary',
  };
}

export function validateResetCode(value) {
  const code = String(value ?? '').trim();
  if (!code) return 'Enter the verification code from your email.';
  if (!/^[0-9]{6,8}$/.test(code)) return 'Enter the 6 to 8 digit code from your email.';
  return '';
}


export function canAccessAdminPortal(role) {
  return role === 'administrator';
}

export function canAccessModeratorPortal(role) {
  return role === 'administrator' || role === 'web_admin';
}

export function canReviewResidentId(role, verificationStatus) {
  if (role === 'administrator') return true;
  if (role === 'web_admin') {
    return verificationStatus === 'pending' || verificationStatus === 'rejected';
  }
  return false;
}

const ADMIN_SECTIONS = new Set(['overview', 'health', 'notifications', 'accounts', 'listings', 'transactions']);
const MODERATOR_SECTIONS = new Set(['listings', 'ids', 'watchlist']);

export function resolvePortalRoute(role, pathname = '/') {
  if (!canAccessModeratorPortal(role)) {
    return { portal: 'denied', section: '', canonicalPath: '/' };
  }

  const cleaned = String(pathname || '/').replace(/\/+$/, '') || '/';
  const segments = cleaned.split('/').filter(Boolean);
  const root = segments[0] || '';
  const sub = segments[1] || '';

  if (role === 'web_admin') {
    const section = root === 'moderator' && MODERATOR_SECTIONS.has(sub) ? sub : 'listings';
    return {
      portal: 'moderator',
      section,
      canonicalPath: `/moderator/${section}`,
    };
  }

  if (root === 'moderator') {
    const section = MODERATOR_SECTIONS.has(sub) ? sub : 'listings';
    return {
      portal: 'moderator',
      section,
      canonicalPath: `/moderator/${section}`,
    };
  }

  const section = root === 'admin' && ADMIN_SECTIONS.has(sub) ? sub : 'overview';
  return {
    portal: 'admin',
    section,
    canonicalPath: `/admin/${section}`,
  };
}

export function filterWatchlist(rows, filter, now = new Date()) {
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
        (row.payment_status || 'unpaid') !== 'paid' &&
        (row.payment_status || 'unpaid') !== 'waived',
    );
  }
  if (filter === 'completed') {
    return rows.filter(row => row.transaction_status === 'returned');
  }
  return rows;
}

export function searchWatchlist(rows, query) {
  if (!String(query ?? '').trim()) return rows;
  return rows.filter(row =>
    matchesSearch(
      [
        row.transaction_id,
        row.transaction_id != null ? `#${row.transaction_id}` : '',
        row.item_name,
        row.borrower_name,
        row.owner_name,
        row.request_type,
        row.payment_status,
        row.transaction_status,
      ],
      query,
    ),
  );
}

export function formatDurationMs(ms) {
  if (ms == null || Number.isNaN(Number(ms))) return '—';
  const value = Math.max(0, Number(ms));
  if (value >= 1000) return `${(value / 1000).toFixed(2)} s`;
  return `${Math.round(value)} ms`;
}

export function formatPercent(numerator, denominator) {
  const num = Number(numerator || 0);
  const den = Number(denominator || 0);
  if (!den || den <= 0) return '0%';
  return `${((num / den) * 100).toFixed(1)}%`;
}
