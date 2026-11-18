import React, { useEffect, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { createClient } from '@supabase/supabase-js';
import './style.css';

const url = import.meta.env.VITE_SUPABASE_URL;
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
const client = url && key ? createClient(url, key) : null;

function App() {
  const [requestReset, setRequestReset] = useState(false);
  const [recovering, setRecovering] = useState(false);
  const [notice, setNotice] = useState('');
  const [session, setSession] = useState(null);
  const [administrator, setAdministrator] = useState(null);
  const [checking, setChecking] = useState(true);
  const [section, setSection] = useState('accounts');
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
    setRows([]);
    const table = { accounts: 'user_accounts', listings: 'equipment_listings', transactions: 'equipment_transactions' }[section];
    const id = { accounts: 'user_id', listings: 'listing_id', transactions: 'transaction_id' }[section];
    const columns = {
      accounts: 'user_id, full_name, account_status',
      listings: 'listing_id, item_name, description, offer_type, listing_status, listing_reviews(review_outcome)',
      transactions: '*',
    }[section];
    let query = client.from(table).select(columns).order(id, { ascending: false }).range(page * 25, page * 25 + 24);
    if (section === 'accounts') query = query.eq('account_role', 'resident');
    if (section === 'listings') {
      query = query
        .order('reviewed_at', { referencedTable: 'listing_reviews', ascending: false })
        .order('review_id', { referencedTable: 'listing_reviews', ascending: false })
        .limit(1, { referencedTable: 'listing_reviews' });
    }
    query.then(({ data, error }) => {
      if (!active) return;
      setRows(data || []);
      setError(error ? 'Could not load records. Try refreshing.' : '');
      setBusy(false);
    });
    return () => { active = false; };
  }, [administrator, section, page, refresh]);

  async function perform(operation) {
    if (busy) return;
    setBusy(true);
    setError('');
    try {
      const result = await operation();
      if (result.error) throw result.error;
      setRefresh(value => value + 1);
    } catch {
      setError('The action could not be completed. Refresh and try again.');
    } finally {
      setBusy(false);
    }
  }

  async function signIn(event) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    await perform(() => client.auth.signInWithPassword({ email: form.get('email'), password: form.get('password') }));
  }

  async function sendReset(event) {
    event.preventDefault();
    const email = new FormData(event.currentTarget).get('email').trim();
    setNotice('');
    await perform(async () => {
      const result = await client.auth.resetPasswordForEmail(email, {
        redirectTo: new URL(window.location.pathname, window.location.origin).href,
      });
      if (!result.error) setNotice('If the email matches an account, check your inbox for a reset link.');
      return result;
    });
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
        setNotice('Password updated. Sign in with your new password.');
      }
      return result;
    });
  }

  if (!client) return <main><h1>HULAM administration</h1><p>Configure the Supabase URL and publishable key to start the dashboard.</p></main>;
  if (recovering && session) return <main className="login"><h1>Choose a new password</h1>
    <form onSubmit={savePassword}>
      <label>New password<input type="password" name="password" autoComplete="new-password" minLength={8} required /></label>
      <label>Confirm password<input type="password" name="confirm" autoComplete="new-password" minLength={8} required /></label>
      <button disabled={busy}>Update password</button>
      {error && <p role="alert">{error}</p>}
    </form>
  </main>;
  if (checking) return <main role="status">Checking your session…</main>;
  if (!session && requestReset) return <main className="login"><h1>Reset your HULAM password</h1>
    <form onSubmit={sendReset}>
      <label>Email<input name="email" type="email" autoComplete="username" required /></label>
      <button disabled={busy}>Send reset link</button>
      {notice && <p role="status">{notice}</p>}
      {error && <p role="alert">{error}</p>}
    </form>
    <button type="button" onClick={() => { setRequestReset(false); setError(''); setNotice(''); }}>Back to sign in</button>
  </main>;
  if (!session) return <main className="login"><h1>HULAM administration</h1><form onSubmit={signIn}>
    <label>Email<input name="email" type="email" autoComplete="username" required /></label>
    <label>Password<input name="password" type="password" autoComplete="current-password" required /></label>
    <button disabled={busy}>Sign in</button>{notice && <p role="status">{notice}</p>}{error && <p role="alert">{error}</p>}
  </form>
    <button type="button" onClick={() => { setRequestReset(true); setError(''); setNotice(''); }}>Forgot password?</button>
  </main>;
  if (!administrator) return <main><h1>Administrator access required</h1><p>This account does not have active administrator access.</p><button onClick={() => client.auth.signOut()}>Sign out</button>{error && <p role="alert">{error}</p>}</main>;

  return <main><header><div><h1>HULAM</h1><p>Administration · {administrator.full_name}</p></div><button onClick={() => perform(() => client.auth.signOut())} disabled={busy}>Sign out</button></header>
    <nav aria-label="Administration">{['accounts', 'listings', 'transactions'].map(name => <button key={name} aria-current={section === name ? 'page' : undefined} onClick={() => { if (name !== section) setRows([]); setSection(name); setPage(0); }} disabled={busy}>{name}</button>)}</nav>
    {error && <p role="alert">{error}</p>}
    <button onClick={() => setRefresh(value => value + 1)} disabled={busy}>Refresh</button>
    {busy && <p role="status">Loading…</p>}
    {!busy && !error && !rows.length && <p>No records found.</p>}
    <div className="records">{rows.map(row => <article key={row.user_id || row.listing_id || row.transaction_id}>
      {section === 'accounts' && <><h2>{row.full_name}</h2><p>{row.account_status}</p><button disabled={busy} onClick={() => perform(() => client.rpc('set_resident_account_status', { target_user_id: row.user_id, new_status: row.account_status === 'active' ? 'inactive' : 'active' }))}>{row.account_status === 'active' ? 'Deactivate' : 'Activate'}</button></>}
      {section === 'listings' && <><h2>{row.item_name}</h2><p>{row.description}</p><p>{row.offer_type} · {row.listing_status}</p>
        <p>Review status: {row.listing_reviews?.[0]?.review_outcome === 'approved'
          ? 'Approved'
          : row.listing_reviews?.[0]?.review_outcome === 'rejected' ? 'Rejected' : 'Pending review'}</p>
        <form onSubmit={event => {
        event.preventDefault();
        const form = new FormData(event.currentTarget);
        perform(() => client.from('listing_reviews').insert({ listing_id: row.listing_id, administrator_id: administrator.user_id, review_outcome: form.get('outcome'), notes: form.get('notes') }));
      }}><label>Review notes<textarea name="notes" /></label><label>Decision<select name="outcome"><option value="approved">Approve</option><option value="rejected">Reject</option></select></label><button disabled={busy}>Submit review</button></form></>}
      {section === 'transactions' && <><h2>Transaction #{row.transaction_id}</h2><p>Request #{row.request_id} · {row.transaction_status}</p>{Object.hasOwn(row, 'deposit_confirmed_at') && <p>Deposit {row.deposit_confirmed_at ? 'confirmed' : 'pending'}</p>}<p>Due {new Date(row.return_due_at).toLocaleString('en-PH', { timeZone: 'Asia/Manila' })} Manila</p>{row.transaction_status === 'released' && new Date(row.return_due_at) < new Date() && <p className="overdue">Overdue</p>}{row.released_at && <p>Picked up {new Date(row.released_at).toLocaleString()}</p>}{row.returned_at && <p>Returned {new Date(row.returned_at).toLocaleString()}</p>}</>}
    </article>)}</div>
    <footer><button disabled={busy || page === 0} onClick={() => setPage(value => value - 1)}>Previous</button><span>Page {page + 1}</span><button disabled={busy || rows.length < 25} onClick={() => setPage(value => value + 1)}>Next</button></footer>
  </main>;
}

createRoot(document.getElementById('root')).render(<App />);
