import test from 'node:test';
import assert from 'node:assert/strict';
import {
  buildAccountConfirmConfig,
  buildAccountsCsv,
  buildListingsCsv,
  buildTransactionsCsv,
  canManageAccounts,
  canReviewListings,
  csvEscape,
  filterAccounts,
  filterListings,
  filterTransactions,
  isTransactionOverdue,
  paginateRows,
  reviewOf,
  searchAccounts,
  searchListings,
  searchTransactions,
  summarizeTransactionsLedger,
  validateEmail,
  validatePasswordReset,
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

test('filterListings splits pending, approved, rejected, and all listings', () => {
  const sample = [
    { listing_id: 1, listing_reviews: [] },
    { listing_id: 2, listing_reviews: [{ review_outcome: 'approved' }] },
    { listing_id: 3, listing_reviews: [{ review_outcome: 'rejected' }] },
  ];

  assert.deepEqual(filterListings(sample, 'pending').map(r => r.listing_id), [1]);
  assert.deepEqual(filterListings(sample, 'approved').map(r => r.listing_id), [2]);
  assert.deepEqual(filterListings(sample, 'rejected').map(r => r.listing_id), [3]);
  assert.deepEqual(filterListings(sample, 'all').map(r => r.listing_id), [1, 2, 3]);
});

test('buildListingsCsv exports catalog review rows and neutralizes formulas', () => {
  const categories = { 3: 'Power Tools', 5: 'Event Gear' };
  const csv = buildListingsCsv([
    {
      listing_id: 21,
      category_id: 3,
      item_name: '=CMD|calc',
      owner: { full_name: 'Marco, Santos' },
      offer_type: 'both',
      rental_rate: 150,
      rate_unit: 'day',
      listing_status: 'active',
      listing_reviews: [{ review_outcome: 'approved', notes: 'Checked photos' }],
    },
    {
      listing_id: 22,
      category_id: 5,
      item_name: 'Folding Table',
      owner: { full_name: 'Ana Reyes' },
      offer_type: 'borrow',
      rental_rate: null,
      rate_unit: null,
      listing_status: 'inactive',
      listing_reviews: [],
    },
  ], categories);

  assert.match(csv, /^Listing ID,Equipment,Category,Owner,Offer,Rental Rate \(PHP\),Rate Unit,Visibility,Review Status,Review Notes/);
  assert.match(csv, /21,'=CMD\|calc,Power Tools,"Marco, Santos",both,150\.00,day,Active,approved,Checked photos/);
  assert.match(csv, /22,Folding Table,Event Gear,Ana Reyes,borrow,,,Hidden by owner,pending,/);
});

test('buildAccountConfirmConfig returns accessible copy and tone for each account action', () => {
  const deactivateCfg = buildAccountConfirmConfig('toggleStatus', {
    full_name: 'Ana Reyes',
    account_status: 'active',
  });
  assert.equal(deactivateCfg.tone, 'danger');
  assert.equal(deactivateCfg.confirmLabel, 'Deactivate account');
  assert.match(deactivateCfg.title, /Deactivate Ana Reyes/);

  const activateCfg = buildAccountConfirmConfig('toggleStatus', {
    full_name: 'Ana Reyes',
    account_status: 'inactive',
  });
  assert.equal(activateCfg.tone, 'primary');
  assert.equal(activateCfg.confirmLabel, 'Activate account');

  const promoteCfg = buildAccountConfirmConfig('toggleWebAdmin', {
    full_name: 'Marco Santos',
    account_role: 'resident',
  });
  assert.equal(promoteCfg.tone, 'primary');
  assert.equal(promoteCfg.confirmLabel, 'Make Web Admin');

  const revokeCfg = buildAccountConfirmConfig('toggleWebAdmin', {
    full_name: 'Marco Santos',
    account_role: 'web_admin',
  });
  assert.equal(revokeCfg.tone, 'danger');
  assert.equal(revokeCfg.confirmLabel, 'Revoke Web Admin');

  const verifyCfg = buildAccountConfirmConfig('verifyId', {
    full_name: 'Liza Cruz',
  });
  assert.equal(verifyCfg.tone, 'primary');
  assert.equal(verifyCfg.confirmLabel, 'Verify ID');
});
