import React, { useEffect, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { createClient } from '@supabase/supabase-js';
import './style.css';

const url = import.meta.env.VITE_SUPABASE_URL;
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
const client = url && key ? createClient(url, key) : null;

const PAGE_SIZE = 25;
// Listings are filtered by their latest review in the browser, so load a
// generous batch at once instead of paging on the server.
const LISTING_BATCH = 200;

const SECTIONS = [
  { id: 'accounts', label: 'Accounts' },
  { id: 'listings', label: 'Listings' },
  { id: 'transactions', label: 'Transactions' },
];

const peso = new Intl.NumberFormat('en-PH', { style: 'currency', currency: 'PHP', maximumFractionDigits: 2 });

function manila(timestamp) {
  return new Date(timestamp).toLocaleString('en-PH', {
    timeZone: 'Asia/Manila', dateStyle: 'medium', timeStyle: 'short',
  });
}

function day(date) {
  return new Date(`${date}T00:00:00+08:00`).toLocaleDateString('en-PH', {
    timeZone: 'Asia/Manila', weekday: 'short', month: 'short', day: 'numeric',
  });
}

function dateRange(start, end) {
  return start === end ? day(start) : `${day(start)} – ${day(end)}`;
}

function offerLabel(listing) {
  const rate = listing.rental_rate == null ? '' : `${peso.format(listing.rental_rate)}/${listing.rate_unit || 'day'}`;
  return { borrow: 'Borrow', rent: `Rent · ${rate}`, both: `Borrow or rent · ${rate}` }[listing.offer_type] || listing.offer_type;
}

function reviewOf(listing) {
  return listing.listing_reviews?.[0]?.review_outcome || 'pending';
}

const TONES = {
  active: 'good', approved: 'good', returned: 'good',
  inactive: 'muted', pending: 'attention', rejected: 'danger',
  awaiting_release: 'attention', released: 'info', overdue: 'danger',
};
const LABELS = {
  active: 'Active', inactive: 'Inactive', approved: 'Approved', rejected: 'Rejected',
  pending: 'Pending review', awaiting_release: 'Awaiting pickup', released: 'With borrower',
  returned: 'Returned', overdue: 'Overdue',
};

function Badge({ value, children }) {
  return <span className={`badge ${TONES[value] || 'muted'}`}>{children || LABELS[value] || value}</span>;
}

function BrandMark({ size = 40 }) {
  return (
    <svg className="brand-mark" width={size} height={size} viewBox="0 0 100 100" role="img" aria-label="HULAM">
      <rect width="100" height="100" rx="28" fill="#193e31" />
      <rect x="27" y="24" width="15" height="52" rx="7.5" fill="#e7eddf" />
      <rect x="58" y="24" width="15" height="52" rx="7.5" fill="#e7eddf" />
      <rect x="34.5" y="44.5" width="31" height="11" rx="5.5" fill="#8fbf8a" />
      <circle cx="50" cy="35.5" r="3.75" fill="#d8eadd" />
    </svg>
  );
}

function ReviewForm({ listing, onSubmit, busy }) {
  const [outcome, setOutcome] = useState('');
  return (
    <form className="review" onSubmit={event => {
      event.preventDefault();
      const notes = new FormData(event.currentTarget).get('notes').trim();
      onSubmit(listing, outcome, notes);
    }}>
      <fieldset>
        <legend>Decision</legend>
        <label className="choice"><input type="radio" name="outcome" value="approved" required
          checked={outcome === 'approved'} onChange={() => setOutcome('approved')} /> Approve and publish</label>
        <label className="choice"><input type="radio" name="outcome" value="rejected"
          checked={outcome === 'rejected'} onChange={() => setOutcome('rejected')} /> Reject</label>
      </fieldset>
      <label>Notes {outcome === 'rejected' ? <span className="hint">(required, say why it was rejected)</span> : <span className="hint">(optional)</span>}
        <textarea name="notes" rows={2} required={outcome === 'rejected'} />
      </label>
      <button className="primary" disabled={busy || !outcome}>Submit review</button>
    </form>
  );
}

function App() {
  const [requestReset, setRequestReset] = useState(false);
  const [recovering, setRecovering] = useState(false);
  const [notice, setNotice] = useState('');
  const [session, setSession] = useState(null);
  const [administrator, setAdministrator] = useState(null);
  const [checking, setChecking] = useState(true);
  const [section, setSection] = useState('accounts');
  const [listingFilter, setListingFilter] = useState('pending');
  const [rows, setRows] = useState([]);
  const [page, setPage] = useState(0);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [refresh, setRefresh] = useState(0);

  useEffect(() => {
    if (!client) { setChecking(false); return; }
    const { data } = client.auth.onAuthStateChange((event, next) => {
      if (event === 'PASSWORD_RECOVERY') setRecovering(true);
      setSession(next);
      setAdministrator(null);
      setRows([]);
      setChecking(Boolean(next));
    });
    return () => data.subscription.unsubscribe();
  }, []);

  useEffect(() => {
    if (!session || recovering) return;
    let active = true;
    client.from('user_accounts').select('user_id, full_name')
      .eq('auth_user_id', session.user.id).eq('account_role', 'administrator')
      .eq('account_status', 'active').maybeSingle().then(({ data, error }) => {
        if (!active) return;
        setAdministrator(data);
        setChecking(false);
        setError(error ? 'Could not verify administrator access. Sign in again.' : '');
      });
    return () => { active = false; };
  }, [session, recovering]);

  useEffect(() => {
    if (!administrator) return;
    let active = true;
    setBusy(true);
    setError('');
    let query;
    if (section === 'accounts') {
      query = client.from('user_accounts').select('user_id, full_name, account_status')
        .eq('account_role', 'resident').order('user_id', { ascending: false })
        .range(page * PAGE_SIZE, page * PAGE_SIZE + PAGE_SIZE - 1);
    } else if (section === 'listings') {
      query = client.from('equipment_listings')
        .select('listing_id, item_name, description, offer_type, rental_rate, rate_unit, listing_status, owner:user_accounts(full_name), listing_reviews(review_outcome, notes)')
        .order('listing_id', { ascending: false })
        .order('reviewed_at', { referencedTable: 'listing_reviews', ascending: false })
        .order('review_id', { referencedTable: 'listing_reviews', ascending: false })
        .limit(1, { referencedTable: 'listing_reviews' })
        .range(0, LISTING_BATCH - 1);
    } else {
      query = client.from('equipment_transactions')
        .select('transaction_id, transaction_status, deposit_confirmed_at, return_due_at, released_at, returned_at, agreed_rental_fee, equipment_requests(requested_start_date, requested_end_date, request_type, requester:user_accounts(full_name), equipment_listings(item_name, owner:user_accounts(full_name)))')
        .order('transaction_id', { ascending: false })
        .range(page * PAGE_SIZE, page * PAGE_SIZE + PAGE_SIZE - 1);
    }
    query.then(({ data, error }) => {
      if (!active) return;
      setRows(data || []);
      setError(error ? 'Could not load records. Use Refresh to try again.' : '');
      setBusy(false);
    });
    return () => { active = false; };
  }, [administrator, section, page, refresh]);

  async function perform(operation, success) {
    if (busy) return false;
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const result = await operation();
      if (result?.error) throw result.error;
      if (success) setNotice(success);
      setRefresh(value => value + 1);
      return true;
    } catch {
      setError('The action could not be completed. Refresh and try again.');
      return false;
    } finally {
      setBusy(false);
    }
  }

  function changeSection(name) {
    if (name === section) return;
    setRows([]);
    setNotice('');
    setSection(name);
    setPage(0);
  }

  async function signIn(event) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    await perform(() => client.auth.signInWithPassword({ email: form.get('email'), password: form.get('password') }));
  }

  async function sendReset(event) {
    event.preventDefault();
    const email = new FormData(event.currentTarget).get('email').trim();
    await perform(() => client.auth.resetPasswordForEmail(email, {
      redirectTo: new URL(window.location.pathname, window.location.origin).href,
    }), 'If the email matches an account, check your inbox for a reset link.');
  }

  async function savePassword(event) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    if (form.get('password') !== form.get('confirm')) {
      setError('The passwords do not match.');
      return;
    }
    await perform(async () => {
      const result = await client.auth.updateUser({ password: form.get('password') });
      if (!result.error) {
        await client.auth.signOut({ scope: 'local' });
        setRecovering(false);
        setRequestReset(false);
      }
      return result;
    }, 'Password updated. Sign in with your new password.');
  }

  function toggleAccount(account) {
    const deactivate = account.account_status === 'active';
    const message = deactivate
      ? `Deactivate ${account.full_name}? They will not be able to use HULAM until an administrator activates the account again.`
      : `Activate ${account.full_name}? They will be able to sign in and use HULAM again.`;
    if (!window.confirm(message)) return;
    perform(() => client.rpc('set_resident_account_status', {
      target_user_id: account.user_id, new_status: deactivate ? 'inactive' : 'active',
    }), `${account.full_name} is now ${deactivate ? 'inactive' : 'active'}.`);
  }

  function submitReview(listing, outcome, notes) {
    perform(() => client.from('listing_reviews').insert({
      listing_id: listing.listing_id, administrator_id: administrator.user_id, review_outcome: outcome, notes: notes || null,
    }), `${listing.item_name} ${outcome === 'approved' ? 'approved and published' : 'rejected'}.`);
  }

  const messages = <>
    {notice && <p className="flash" role="status">{notice}</p>}
    {error && <p className="error" role="alert">{error}</p>}
  </>;

  if (!client) return <main className="login"><BrandMark /><h1>HULAM administration</h1><p>Configure the Supabase URL and publishable key to start the dashboard.</p></main>;

  if (recovering && session) return <main className="login">
    <BrandMark /><h1>Choose a new password</h1>
    <form className="card" onSubmit={savePassword}>
      <label>New password<input type="password" name="password" autoComplete="new-password" minLength={8} required /></label>
      <label>Confirm password<input type="password" name="confirm" autoComplete="new-password" minLength={8} required /></label>
      <button className="primary" disabled={busy}>Update password</button>
      {messages}
    </form>
  </main>;

  if (checking) return <main className="login" role="status"><BrandMark /><p>Checking your session…</p></main>;

  if (!session && requestReset) return <main className="login">
    <BrandMark /><h1>Reset your password</h1>
    <form className="card" onSubmit={sendReset}>
      <label>Email<input name="email" type="email" autoComplete="username" required /></label>
      <button className="primary" disabled={busy}>Send reset link</button>
      {messages}
      <button type="button" className="link" onClick={() => { setRequestReset(false); setError(''); setNotice(''); }}>Back to sign in</button>
    </form>
  </main>;

  if (!session) return <main className="login">
    <BrandMark /><h1>HULAM administration</h1>
    <form className="card" onSubmit={signIn}>
      <label>Email<input name="email" type="email" autoComplete="username" required /></label>
      <label>Password<input name="password" type="password" autoComplete="current-password" required /></label>
      <button className="primary" disabled={busy}>Sign in</button>
      {messages}
      <button type="button" className="link" onClick={() => { setRequestReset(true); setError(''); setNotice(''); }}>Forgot password?</button>
    </form>
  </main>;

  if (!administrator) return <main className="login">
    <BrandMark /><h1>Administrator access required</h1>
    <div className="card"><p>This account does not have active administrator access.</p>
      <button onClick={() => client.auth.signOut()}>Sign out</button>{messages}</div>
  </main>;

  const pendingCount = section === 'listings' ? rows.filter(row => reviewOf(row) === 'pending').length : 0;
  const listingRows = section === 'listings' && listingFilter === 'pending'
    ? rows.filter(row => reviewOf(row) === 'pending') : rows;
  const shown = section === 'listings' ? listingRows.slice(page * PAGE_SIZE, page * PAGE_SIZE + PAGE_SIZE) : rows;
  const hasNext = section === 'listings' ? listingRows.length > (page + 1) * PAGE_SIZE : rows.length === PAGE_SIZE;
  const emptyText = {
    accounts: 'No resident accounts yet.',
    listings: listingFilter === 'pending' ? 'No listings are waiting for review.' : 'No listings yet.',
    transactions: 'No transactions yet.',
  }[section];

  return <main>
    <header className="topbar">
      <div className="brand"><BrandMark size={44} /><div><h1>HULAM Admin</h1><p>Signed in as {administrator.full_name}</p></div></div>
      <button onClick={() => perform(() => client.auth.signOut())} disabled={busy}>Sign out</button>
    </header>

    <div className="toolbar">
      <nav aria-label="Administration" className="tabs">
        {SECTIONS.map(({ id, label }) => <button key={id} aria-current={section === id ? 'page' : undefined}
          onClick={() => changeSection(id)} disabled={busy}>{label}</button>)}
      </nav>
      <button onClick={() => { setNotice(''); setRefresh(value => value + 1); }} disabled={busy}>Refresh</button>
    </div>

    {section === 'listings' && <div className="segmented" role="group" aria-label="Show listings">
      <button aria-pressed={listingFilter === 'pending'} onClick={() => { setListingFilter('pending'); setPage(0); }}>
        Needs review{busy ? '' : ` (${pendingCount})`}</button>
      <button aria-pressed={listingFilter === 'all'} onClick={() => { setListingFilter('all'); setPage(0); }}>All listings</button>
    </div>}

    {messages}
    {busy && <p role="status" className="muted">Loading…</p>}
    {!busy && !error && !shown.length && <p className="empty">{emptyText}</p>}

    <div className="records">{shown.map(row => {
      if (section === 'accounts') return <article key={row.user_id}>
        <div className="row"><h2>{row.full_name}</h2><Badge value={row.account_status} /></div>
        <p className="muted">Resident</p>
        <button disabled={busy} className={row.account_status === 'active' ? 'danger' : ''} onClick={() => toggleAccount(row)}>
          {row.account_status === 'active' ? 'Deactivate' : 'Activate'}</button>
      </article>;

      if (section === 'listings') {
        const review = reviewOf(row);
        const notes = row.listing_reviews?.[0]?.notes;
        return <article key={row.listing_id}>
          <div className="row"><h2>{row.item_name}</h2><Badge value={review} /></div>
          <p className="muted">Owner · {row.owner?.full_name || 'Unknown'}</p>
          <p>{row.description}</p>
          <p><strong>{offerLabel(row)}</strong> · Listing {row.listing_status === 'active' ? 'active' : 'hidden by owner'}</p>
          {notes && <p className="muted">Review note: {notes}</p>}
          {review === 'pending'
            ? <ReviewForm listing={row} onSubmit={submitReview} busy={busy} />
            : <details><summary>Change decision</summary><ReviewForm listing={row} onSubmit={submitReview} busy={busy} /></details>}
        </article>;
      }

      const request = row.equipment_requests || {};
      const listing = request.equipment_listings || {};
      const overdue = row.transaction_status === 'released' && new Date(row.return_due_at) < new Date();
      return <article key={row.transaction_id}>
        <div className="row"><h2>{listing.item_name || 'Equipment'}</h2>
          <Badge value={overdue ? 'overdue' : row.transaction_status} /></div>
        <p className="muted">{request.requester?.full_name || 'Borrower'} from {listing.owner?.full_name || 'owner'} · {request.request_type === 'rent' ? 'Rental' : 'Borrowing'}</p>
        {request.requested_start_date && <p>{dateRange(request.requested_start_date, request.requested_end_date)}</p>}
        {row.agreed_rental_fee != null && <p>Agreed fee {peso.format(row.agreed_rental_fee)}</p>}
        <dl>
          <dt>Deposit</dt><dd>{row.deposit_confirmed_at ? `Confirmed ${manila(row.deposit_confirmed_at)}` : 'Not confirmed yet'}</dd>
          <dt>Return due</dt><dd>{manila(row.return_due_at)}</dd>
          {row.released_at && <><dt>Picked up</dt><dd>{manila(row.released_at)}</dd></>}
          {row.returned_at && <><dt>Returned</dt><dd>{manila(row.returned_at)}</dd></>}
        </dl>
        <p className="ref">Ref #{row.transaction_id} · times in Manila</p>
      </article>;
    })}</div>

    {(page > 0 || hasNext) && <footer>
      <button disabled={busy || page === 0} onClick={() => setPage(value => value - 1)}>Previous</button>
      <span>Page {page + 1}</span>
      <button disabled={busy || !hasNext} onClick={() => setPage(value => value + 1)}>Next</button>
    </footer>}
  </main>;
}

createRoot(document.getElementById('root')).render(<App />);
