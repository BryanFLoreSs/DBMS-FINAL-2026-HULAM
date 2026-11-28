import test from 'node:test';
import assert from 'node:assert/strict';
import {
  buildTransactionsCsv,
  canManageAccounts,
  canReviewListings,
  csvEscape,
  filterAccounts,
  filterTransactions,
  reviewOf,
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

test('filterTransactions splits attention vs completed rows', () => {
  const sample = [
    { transaction_id: 10, transaction_status: 'awaiting_release' },
    { transaction_id: 11, transaction_status: 'released' },
    { transaction_id: 12, transaction_status: 'returned' },
  ];

  assert.deepEqual(filterTransactions(sample, 'attention').map(r => r.transaction_id), [10, 11]);
  assert.deepEqual(filterTransactions(sample, 'completed').map(r => r.transaction_id), [12]);
  assert.deepEqual(filterTransactions(sample, 'all').map(r => r.transaction_id), [10, 11, 12]);
});

test('reviewOf defaults to pending when listing_reviews is empty', () => {
  assert.equal(reviewOf({ listing_reviews: [] }), 'pending');
  assert.equal(reviewOf({ listing_reviews: [{ review_outcome: 'approved' }] }), 'approved');
});

test('csvEscape neutralizes spreadsheet formulas and quotes commas/quotes', () => {
  assert.equal(csvEscape('=SUM(A1:A2)'), "'=SUM(A1:A2)");
  assert.equal(csvEscape('Drill, "Heavy"'), '"Drill, ""Heavy"""');
});

test('buildTransactionsCsv exports header, rental fee, and maintainer service fee', () => {
  const csv = buildTransactionsCsv([
    {
      transaction_id: 42,
      agreed_rental_fee: 300,
      service_fee: 15,
      payment_status: 'paid',
      transaction_status: 'returned',
      return_due_at: '2026-11-28T15:59:00Z',
      equipment_requests: {
        request_type: 'rent',
        requester: { full_name: 'Ana, Santos' },
        equipment_listings: { item_name: 'Pressure Washer', owner: { full_name: 'Marco Reyes' } },
      },
    },
  ]);

  assert.match(csv, /^Ref,Equipment,Type,Borrower,Owner,Rental Fee \(PHP\),Maintainer Service Fee \(PHP\)/);
  assert.match(csv, /42,Pressure Washer,Rental,"Ana, Santos",Marco Reyes,300\.00,15\.00,paid,returned/);
});
