import test from 'node:test';
import assert from 'node:assert/strict';
import {
  buildAccountConfirmConfig,
  buildAccountsCsv,
  buildListingsCsv,
  buildTransactionsCsv,
  canAccessAdminPortal,
  canAccessModeratorPortal,
  canManageAccounts,
  canReviewListings,
  canReviewResidentId,
  csvEscape,
  filterAccounts,
  filterListings,
  filterTransactions,
  filterWatchlist,
  formatDurationMs,
  formatPercent,
  isTransactionOverdue,
  normalizeAdminPrefs,
  offerLabel,
  paginateRows,
  resolvePortalRoute,
  reviewOf,
  searchAccounts,
  searchListings,
  searchTransactions,
  searchWatchlist,
  summarizeTransactionsLedger,
  validateEmail,
  validatePasswordReset,
  validateResetCode,
} from './admin_helpers.js';

test('RBAC role predicates distinguish System Admin, Web Admin, and Resident', () => {
  assert.equal(canManageAccounts('administrator'), true);
  assert.equal(canManageAccounts('web_admin'), false);
  assert.equal(canManageAccounts('resident'), false);

  assert.equal(canReviewListings('administrator'), true);
  assert.equal(canReviewListings('web_admin'), true);
  assert.equal(canReviewListings('resident'), false);
});

test('filterAccounts filters by pending_id, web_admin, active, inactive, and all', () => {
  const sample = [
    { user_id: 1, account_role: 'resident', account_status: 'active', verification_status: 'pending' },
    { user_id: 2, account_role: 'web_admin', account_status: 'active', verification_status: 'verified' },
    { user_id: 3, account_role: 'resident', account_status: 'inactive', verification_status: 'rejected' },
  ];

  assert.deepEqual(filterAccounts(sample, 'all').map(r => r.user_id), [1, 2, 3]);
  assert.deepEqual(filterAccounts(sample, 'pending_id').map(r => r.user_id), [1]);
  assert.deepEqual(filterAccounts(sample, 'web_admin').map(r => r.user_id), [2]);
  assert.deepEqual(filterAccounts(sample, 'active').map(r => r.user_id), [1, 2]);
  assert.deepEqual(filterAccounts(sample, 'inactive').map(r => r.user_id), [3]);
});

test('filterTransactions splits attention, overdue, unpaid, and completed rows', () => {
  const now = new Date('2026-11-29T00:00:00Z');
  const sample = [
    {
      transaction_id: 10,
      transaction_status: 'awaiting_release',
      payment_status: 'unpaid',
      return_due_at: '2026-11-30T15:59:00Z',
      equipment_requests: { request_type: 'rent' },
    },
    {
      transaction_id: 11,
      transaction_status: 'released',
      payment_status: 'paid',
      return_due_at: '2026-11-28T15:59:00Z',
      equipment_requests: { request_type: 'rent' },
    },
    {
      transaction_id: 12,
      transaction_status: 'returned',
      payment_status: 'paid',
      return_due_at: '2026-11-27T15:59:00Z',
      equipment_requests: { request_type: 'rent' },
    },
    {
      transaction_id: 13,
      transaction_status: 'released',
      payment_status: 'waived',
      return_due_at: '2026-12-01T15:59:00Z',
      equipment_requests: { request_type: 'borrow' },
    },
  ];

  assert.deepEqual(filterTransactions(sample, 'attention', now).map(r => r.transaction_id), [10, 11, 13]);
  assert.deepEqual(filterTransactions(sample, 'overdue', now).map(r => r.transaction_id), [11]);
  assert.deepEqual(filterTransactions(sample, 'unpaid', now).map(r => r.transaction_id), [10]);
  assert.deepEqual(filterTransactions(sample, 'completed', now).map(r => r.transaction_id), [12]);
  assert.deepEqual(filterTransactions(sample, 'all', now).map(r => r.transaction_id), [10, 11, 12, 13]);
});

test('isTransactionOverdue checks released status and past due timestamp', () => {
  const now = new Date('2026-11-29T00:00:00Z');
  assert.equal(isTransactionOverdue({ transaction_status: 'released', return_due_at: '2026-11-28T15:59:00Z' }, now), true);
  assert.equal(isTransactionOverdue({ transaction_status: 'released', return_due_at: '2026-11-30T15:59:00Z' }, now), false);
  assert.equal(isTransactionOverdue({ transaction_status: 'returned', return_due_at: '2026-11-28T15:59:00Z' }, now), false);
  assert.equal(isTransactionOverdue({ transaction_status: 'awaiting_release', return_due_at: '2026-11-28T15:59:00Z' }, now), false);
  assert.equal(isTransactionOverdue({ transaction_status: 'released', return_due_at: 'not-a-date' }, now), false);
});

test('searchAccounts matches name, #id, role, and verification status', () => {
  const accounts = [
    { user_id: 7, full_name: 'Ana Reyes', account_role: 'resident', verification_status: 'pending' },
    { user_id: 14, full_name: 'Marco Santos', account_role: 'web_admin', verification_status: 'verified' },
  ];

  assert.equal(searchAccounts(accounts, '').length, 2);
  assert.deepEqual(searchAccounts(accounts, 'ana').map(r => r.user_id), [7]);
  assert.deepEqual(searchAccounts(accounts, '#14').map(r => r.user_id), [14]);
  assert.deepEqual(searchAccounts(accounts, 'web_admin').map(r => r.user_id), [14]);
  assert.deepEqual(searchAccounts(accounts, 'pending').map(r => r.user_id), [7]);
});

test('searchListings matches item name, owner, category, and #id', () => {
  const categories = { 3: 'Power Tools', 5: 'Event Gear' };
  const listings = [
    { listing_id: 21, category_id: 3, item_name: 'Cordless Drill', description: '18V kit', owner: { full_name: 'Marco' }, listing_reviews: [] },
    { listing_id: 22, category_id: 5, item_name: 'Folding Table', description: '6ft plastic', owner: { full_name: 'Liza' }, listing_reviews: [{ review_outcome: 'approved' }] },
  ];

  assert.deepEqual(searchListings(listings, 'power tools', categories).map(r => r.listing_id), [21]);
  assert.deepEqual(searchListings(listings, 'liza', categories).map(r => r.listing_id), [22]);
  assert.deepEqual(searchListings(listings, '#21', categories).map(r => r.listing_id), [21]);
  assert.deepEqual(searchListings(listings, '18v', categories).map(r => r.listing_id), [21]);
});

test('searchTransactions matches #ref, item, borrower, owner, and payment status', () => {
  const txs = [
    {
      transaction_id: 42,
      payment_status: 'paid',
      transaction_status: 'released',
      equipment_requests: {
        requester: { full_name: 'Ana Reyes' },
        equipment_listings: { item_name: 'Pressure Washer', owner: { full_name: 'Marco Santos' } },
      },
    },
    {
      transaction_id: 43,
      payment_status: 'unpaid',
      transaction_status: 'awaiting_release',
      equipment_requests: {
        requester: { full_name: 'Carlo Cruz' },
        equipment_listings: { item_name: 'Ladder', owner: { full_name: 'Elena Lim' } },
      },
    },
  ];

  assert.deepEqual(searchTransactions(txs, '#42').map(r => r.transaction_id), [42]);
  assert.deepEqual(searchTransactions(txs, 'carlo').map(r => r.transaction_id), [43]);
  assert.deepEqual(searchTransactions(txs, 'elena').map(r => r.transaction_id), [43]);
  assert.deepEqual(searchTransactions(txs, 'washer').map(r => r.transaction_id), [42]);
});

test('reviewOf defaults to pending when listing_reviews is empty', () => {
  assert.equal(reviewOf({ listing_reviews: [] }), 'pending');
  assert.equal(reviewOf({ listing_reviews: [{ review_outcome: 'approved' }] }), 'approved');
});

test('csvEscape neutralizes spreadsheet formulas and quotes commas/quotes', () => {
  assert.equal(csvEscape('=SUM(A1:A2)'), "'=SUM(A1:A2)");
  assert.equal(csvEscape('Drill, "Heavy"'), '"Drill, ""Heavy"""');
});

test('buildTransactionsCsv exports header, fees, milestones, booking dates, and overdue status', () => {
  const now = new Date('2026-11-29T00:00:00Z');
  const csv = buildTransactionsCsv([
    {
      transaction_id: 42,
      agreed_rental_fee: 300,
      service_fee: 15,
      payment_method: 'paymongo',
      payment_status: 'paid',
      transaction_status: 'released',
      deposit_confirmed_at: '2026-11-27T08:30:00Z',
      released_at: '2026-11-28T01:00:00Z',
      returned_at: null,
      return_due_at: '2026-11-28T15:59:00Z',
      paid_at: '2026-11-27T08:30:00Z',
      equipment_requests: {
        request_type: 'rent',
        requested_start_date: '2026-11-28',
        requested_end_date: '2026-11-29',
        requester: { full_name: 'Ana, Santos' },
        equipment_listings: { item_name: 'Pressure Washer', owner: { full_name: 'Marco Reyes' } },
      },
    },
  ], now);

  assert.match(csv, /^Ref,Equipment,Type,Borrower,Owner,Rental Fee \(PHP\),Maintainer Service Fee \(PHP\),Payment Status,Transaction Status,Return Due \(ISO\),Paid At \(ISO\),Overdue,Booking Dates,Payment Method,Deposit Confirmed \(ISO\),Released \(ISO\),Returned \(ISO\)/);
  assert.match(csv, /42,Pressure Washer,Rental,"Ana, Santos",Marco Reyes,300\.00,15\.00,paid,released,2026-11-28T15:59:00Z,2026-11-27T08:30:00Z,Yes,2026-11-28 to 2026-11-29,paymongo,2026-11-27T08:30:00Z,2026-11-28T01:00:00Z,/);
});

test('buildAccountsCsv exports resident roster and neutralizes formula injection', () => {
  const csv = buildAccountsCsv([
    {
      user_id: 7,
      full_name: '=HYPERLINK("bad")',
      account_role: 'resident',
      account_status: 'active',
      verification_status: 'rejected',
      verification_notes: 'Blurry ID photo',
    },
  ]);

  assert.match(csv, /^User ID,Full Name,Role,Account Status,Barangay ID Status,ID Notes/);
  assert.match(csv, /7,"'=HYPERLINK\(""bad""\)",resident,active,rejected,Blurry ID photo/);
});

test('summarizeTransactionsLedger aggregates fees, volumes, unpaid rentals, and overdue counts', () => {
  const now = new Date('2026-11-29T00:00:00Z');
  const summary = summarizeTransactionsLedger([
    {
      transaction_id: 1,
      agreed_rental_fee: 400,
      service_fee: 20,
      payment_status: 'paid',
      transaction_status: 'released',
      return_due_at: '2026-11-28T15:59:00Z',
      equipment_requests: { request_type: 'rent' },
    },
    {
      transaction_id: 2,
      agreed_rental_fee: 200,
      service_fee: 10,
      payment_status: 'unpaid',
      transaction_status: 'awaiting_release',
      return_due_at: '2026-11-30T15:59:00Z',
      equipment_requests: { request_type: 'rent' },
    },
    {
      transaction_id: 3,
      agreed_rental_fee: null,
      service_fee: 0,
      payment_status: 'waived',
      transaction_status: 'returned',
      return_due_at: '2026-11-27T15:59:00Z',
      equipment_requests: { request_type: 'borrow' },
    },
  ], now);

  assert.deepEqual(summary, {
    count: 3,
    overdueCount: 1,
    paidTransactionCount: 1,
    unpaidRentalCount: 1,
    collectedServiceFees: 20,
    pendingServiceFees: 10,
    paidRentalVolume: 400,
    totalRentalVolume: 600,
    totalServiceFees: 30,
  });
});

test('paginateRows slices items, computes totalPages, and clamps out-of-range page', () => {
  const items = Array.from({ length: 55 }, (_, i) => i + 1);
  const first = paginateRows(items, 0, 25);
  assert.equal(first.items.length, 25);
  assert.equal(first.page, 0);
  assert.equal(first.totalPages, 3);
  assert.equal(first.hasNext, true);

  const clamped = paginateRows(items, 9, 25);
  assert.equal(clamped.page, 2);
  assert.deepEqual(clamped.items, [51, 52, 53, 54, 55]);
  assert.equal(clamped.hasNext, false);
});

test('validateEmail and validatePasswordReset enforce accessible field rules', () => {
  assert.equal(validateEmail(''), 'Enter your email address.');
  assert.equal(validateEmail('not-an-email'), 'Enter a full email address, like name@example.com.');
  assert.equal(validateEmail('admin@barangay10.ph'), '');

  assert.deepEqual(validatePasswordReset('short', 'short'), {
    password: 'Use at least 8 characters.',
    confirm: '',
  });
  assert.deepEqual(validatePasswordReset('validpass1', 'mismatch1'), {
    password: '',
    confirm: 'The passwords do not match.',
  });
  assert.deepEqual(validatePasswordReset('validpass1', 'validpass1'), {
    password: '',
    confirm: '',
  });
});

test('filterListings filters by pending, approved, rejected, and all', () => {
  const listings = [
    { listing_id: 1, listing_reviews: [] },
    { listing_id: 2, listing_reviews: [{ review_outcome: 'approved' }] },
    { listing_id: 3, listing_reviews: [{ review_outcome: 'rejected' }] },
  ];

  assert.deepEqual(filterListings(listings, 'pending').map(r => r.listing_id), [1]);
  assert.deepEqual(filterListings(listings, 'approved').map(r => r.listing_id), [2]);
  assert.deepEqual(filterListings(listings, 'rejected').map(r => r.listing_id), [3]);
  assert.deepEqual(filterListings(listings, 'all').map(r => r.listing_id), [1, 2, 3]);
});

test('offerLabel formats borrow, rent, and both offers', () => {
  assert.equal(offerLabel({ offer_type: 'borrow', rental_rate: null }), 'Borrow');
  assert.equal(offerLabel({ offer_type: 'rent', rental_rate: 150, rate_unit: 'day' }), 'Rent · ₱150.00/day');
  assert.equal(offerLabel({ offer_type: 'both', rental_rate: 75 }), 'Borrow or rent · ₱75.00/day');
});

test('buildListingsCsv exports listing catalog with review notes and formula protection', () => {
  const categories = { 3: 'Power Tools' };
  const csv = buildListingsCsv([
    {
      listing_id: 21,
      category_id: 3,
      item_name: '=Drill, Pro',
      offer_type: 'both',
      rental_rate: 200,
      rate_unit: 'day',
      listing_status: 'active',
      owner: { full_name: 'Marco Santos' },
      listing_reviews: [{ review_outcome: 'rejected', notes: 'Missing serial photo' }],
    },
  ], categories);

  assert.match(csv, /^Listing ID,Equipment,Owner,Category,Offer,Listing Status,Review Status,Review Notes/);
  assert.match(csv, /21,"'=Drill, Pro",Marco Santos,Power Tools,Borrow or rent · ₱200\.00\/day,Active,rejected,Missing serial photo/);
});

test('normalizeAdminPrefs validates persisted section and filters including approved/rejected', () => {
  assert.deepEqual(normalizeAdminPrefs({
    section: 'listings',
    listingFilter: 'rejected',
    accountFilter: 'pending_id',
    txFilter: 'overdue',
  }), {
    section: 'listings',
    listingFilter: 'rejected',
    accountFilter: 'pending_id',
    txFilter: 'overdue',
  });

  assert.deepEqual(normalizeAdminPrefs({
    section: 'unknown',
    listingFilter: 'invalid',
    accountFilter: 'invalid',
    txFilter: 'invalid',
  }), {
    section: 'accounts',
    listingFilter: 'pending',
    accountFilter: 'all',
    txFilter: 'all',
  });
});


test('validateResetCode requires a 6 to 8 digit verification code', () => {
  assert.notEqual(validateResetCode(''), '');
  assert.notEqual(validateResetCode('12345'), '');
  assert.notEqual(validateResetCode('abc123'), '');
  assert.equal(validateResetCode('123456'), '');
  assert.equal(validateResetCode(' 12345678 '), '');
});


test('portal access and ID review predicates enforce Admin vs Moderator boundaries', () => {
  assert.equal(canAccessAdminPortal('administrator'), true);
  assert.equal(canAccessAdminPortal('web_admin'), false);
  assert.equal(canAccessAdminPortal('resident'), false);

  assert.equal(canAccessModeratorPortal('administrator'), true);
  assert.equal(canAccessModeratorPortal('web_admin'), true);
  assert.equal(canAccessModeratorPortal('resident'), false);

  assert.equal(canReviewResidentId('administrator', 'verified'), true);
  assert.equal(canReviewResidentId('administrator', 'pending'), true);
  assert.equal(canReviewResidentId('web_admin', 'pending'), true);
  assert.equal(canReviewResidentId('web_admin', 'rejected'), true);
  assert.equal(canReviewResidentId('web_admin', 'verified'), false);
  assert.equal(canReviewResidentId('resident', 'pending'), false);
});

test('resolvePortalRoute redirects web_admin away from /admin and defaults each role cleanly', () => {
  assert.deepEqual(resolvePortalRoute('web_admin', '/admin/overview'), {
    portal: 'moderator',
    section: 'listings',
    canonicalPath: '/moderator/listings',
  });
  assert.deepEqual(resolvePortalRoute('web_admin', '/admin/health'), {
    portal: 'moderator',
    section: 'listings',
    canonicalPath: '/moderator/listings',
  });
  assert.deepEqual(resolvePortalRoute('web_admin', '/moderator/ids'), {
    portal: 'moderator',
    section: 'ids',
    canonicalPath: '/moderator/ids',
  });
  assert.deepEqual(resolvePortalRoute('administrator', '/'), {
    portal: 'admin',
    section: 'overview',
    canonicalPath: '/admin/overview',
  });
  assert.deepEqual(resolvePortalRoute('administrator', '/admin/health'), {
    portal: 'admin',
    section: 'health',
    canonicalPath: '/admin/health',
  });
  assert.deepEqual(resolvePortalRoute('administrator', '/admin/notifications'), {
    portal: 'admin',
    section: 'notifications',
    canonicalPath: '/admin/notifications',
  });
  assert.deepEqual(resolvePortalRoute('web_admin', '/admin/notifications'), {
    portal: 'moderator',
    section: 'listings',
    canonicalPath: '/moderator/listings',
  });
  assert.deepEqual(resolvePortalRoute('administrator', '/moderator/watchlist'), {
    portal: 'moderator',
    section: 'watchlist',
    canonicalPath: '/moderator/watchlist',
  });
  assert.deepEqual(resolvePortalRoute('resident', '/admin/overview'), {
    portal: 'denied',
    section: '',
    canonicalPath: '/',
  });
});

test('filterWatchlist and searchWatchlist handle flat moderator_list_watchlist rows', () => {
  const now = new Date('2026-12-08T00:00:00Z');
  const rows = [
    {
      transaction_id: 101,
      item_name: 'Cordless Drill',
      borrower_name: 'Ana Reyes',
      owner_name: 'Marco Santos',
      request_type: 'rent',
      transaction_status: 'released',
      payment_status: 'paid',
      return_due_at: '2026-12-07T15:59:00Z',
    },
    {
      transaction_id: 102,
      item_name: 'Folding Table',
      borrower_name: 'Liza Cruz',
      owner_name: 'Marco Santos',
      request_type: 'borrow',
      transaction_status: 'awaiting_release',
      payment_status: 'unpaid',
      return_due_at: '2026-12-10T15:59:00Z',
    },
    {
      transaction_id: 103,
      item_name: 'Ladder',
      borrower_name: 'Pedro Diaz',
      owner_name: 'Ana Reyes',
      request_type: 'rent',
      transaction_status: 'returned',
      payment_status: 'paid',
      return_due_at: '2026-12-06T15:59:00Z',
    },
  ];

  assert.deepEqual(filterWatchlist(rows, 'overdue', now).map(r => r.transaction_id), [101]);
  assert.deepEqual(filterWatchlist(rows, 'unpaid', now).map(r => r.transaction_id), [102]);
  assert.deepEqual(filterWatchlist(rows, 'attention', now).map(r => r.transaction_id), [101, 102]);
  assert.deepEqual(filterWatchlist(rows, 'completed', now).map(r => r.transaction_id), [103]);
  assert.deepEqual(searchWatchlist(rows, 'drill').map(r => r.transaction_id), [101]);
  assert.deepEqual(searchWatchlist(rows, '#102').map(r => r.transaction_id), [102]);
  assert.deepEqual(searchWatchlist(rows, 'pedro').map(r => r.transaction_id), [103]);
});

test('formatDurationMs and formatPercent format telemetry and KPI metrics safely', () => {
  assert.equal(formatDurationMs(null), '—');
  assert.equal(formatDurationMs(42), '42 ms');
  assert.equal(formatDurationMs(1450), '1.45 s');
  assert.equal(formatPercent(0, 0), '0%');
  assert.equal(formatPercent(3, 10), '30.0%');
});
