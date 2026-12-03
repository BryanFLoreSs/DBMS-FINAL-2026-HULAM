import React, { useEffect, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { createClient } from '@supabase/supabase-js';
import {
  buildAccountConfirmConfig,
  buildAccountsCsv,
  buildListingsCsv,
  buildTransactionsCsv,
  canManageAccounts,
  filterAccounts,
  filterListings,
  filterTransactions,
  isTransactionOverdue,
  normalizeAdminPrefs,
  offerLabel,
  paginateRows,
  reviewOf,
  searchAccounts,
  searchListings,
  searchTransactions,
  summarizeTransactionsLedger,
  validateEmail,
  validatePasswordReset,
} from './admin_helpers.js';
import './style.css';

const url = import.meta.env.VITE_SUPABASE_URL;
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
const client = url && key ? createClient(url, key) : null;

const PAGE_SIZE = 25;
// Load a generous batch per section so search, filters, ledger totals, and CSV
// export operate across the whole dataset instead of only the current page.
const BATCH_SIZE = 200;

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

const TONES = {
  active: 'good', approved: 'good', returned: 'good', administrator: 'good', verified: 'good', paid: 'good',
  inactive: 'muted', resident: 'muted', waived: 'muted', pending: 'attention', pending_id: 'attention', unpaid: 'attention',
  rejected: 'danger', rejected_id: 'danger', failed: 'danger',
  awaiting_release: 'attention', released: 'info', web_admin: 'info', overdue: 'danger',
};
const LABELS = {
  active: 'Active', inactive: 'Inactive', approved: 'Approved', rejected: 'Rejected',
  pending: 'Pending review', awaiting_release: 'Awaiting pickup', released: 'With borrower',
  returned: 'Returned', overdue: 'Overdue',
  resident: 'Resident', web_admin: 'Web Admin', administrator: 'System Admin',
  verified: 'ID Verified', pending_id: 'ID Pending', rejected_id: 'ID Rejected',
  paid: 'Paid (PayMongo)', unpaid: 'Unpaid', failed: 'Payment failed', waived: 'Free borrow',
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

const LOGIN_STEPS = ['Checking your details', 'Signing in securely', 'Checking administrator access'];

function validateField(name, value) {
  if (name === 'email') return validateEmail(value);
  if (name === 'password' && !value) return 'Enter your password.';
  return '';
}

function StepProgress({ step, failed }) {
  const done = step >= LOGIN_STEPS.length;
  const current = LOGIN_STEPS[Math.min(step, LOGIN_STEPS.length - 1)];
  const label = failed ? `Stopped at: ${current}` : done ? 'Done' : `${current} (step ${step + 1} of ${LOGIN_STEPS.length})`;
  const value = done ? 1 : (step + 0.5) / LOGIN_STEPS.length;
  return <div className={`steps${failed ? ' failed' : ''}`}>
    <div className="track" role="progressbar" aria-label="Sign-in progress" aria-valuemin={0} aria-valuemax={100}
      aria-valuenow={Math.round(value * 100)} aria-valuetext={label}>
      <div className="fill" style={{ transform: `scaleX(${value})` }} />
    </div>
    <p className="step-label" role="status" key={label}>{label}</p>
  </div>;
}

function PasswordInput({ label, name, autoComplete, value, onChange, onBlur, error, errorId, disabled }) {
  const [visible, setVisible] = useState(false);
  return (
    <label>{label}
      <span className="password-field">
        <input
          name={name}
          type={visible ? 'text' : 'password'}
          autoComplete={autoComplete}
          value={value}
          onChange={onChange}
          onBlur={onBlur}
          aria-invalid={Boolean(error) || undefined}
          aria-describedby={error ? errorId : undefined}
          disabled={disabled}
        />
        <button
          type="button"
          className="quiet compact password-toggle"
          aria-label={visible ? `Hide ${label.toLowerCase()}` : `Show ${label.toLowerCase()}`}
          aria-pressed={visible}
          disabled={disabled}
          onClick={() => setVisible(current => !current)}
        >
          {visible ? 'Hide' : 'Show'}
        </button>
      </span>
      {error && <span className="field-error" id={errorId}>{error}</span>}
    </label>
  );
}

function LoginForm({ client, onForgot }) {
  const [values, setValues] = useState({ email: '', password: '' });
  const [errors, setErrors] = useState({});
  const [touched, setTouched] = useState({});
  const [step, setStep] = useState(null);
  const [failed, setFailed] = useState(false);
  const [error, setError] = useState('');
  const [shake, setShake] = useState(0);
  const busy = step !== null && !failed;
  const emailValid = !validateField('email', values.email);

  function change(event) {
    const { name, value } = event.target;
    setValues(current => ({ ...current, [name]: value }));
    // After a field has been left once, update its message as the user fixes it.
    if (touched[name]) setErrors(current => ({ ...current, [name]: validateField(name, value) }));
  }

  function blur(event) {
    const { name, value } = event.target;
    setTouched(current => ({ ...current, [name]: true }));
    setErrors(current => ({ ...current, [name]: validateField(name, value) }));
  }

  async function submit(event) {
    event.preventDefault();
    const found = { email: validateField('email', values.email), password: validateField('password', values.password) };
    setErrors(found);
    setTouched({ email: true, password: true });
    const firstInvalid = Object.keys(found).find(name => found[name]);
    if (firstInvalid) {
      setShake(value => value + 1);
      event.currentTarget.elements[firstInvalid].focus();
      return;
    }
    setError('');
    setFailed(false);
    setStep(1);
    try {
      const result = await client.auth.signInWithPassword({ email: values.email.trim(), password: values.password });
      if (result.error) throw result.error;
      setStep(2);
    } catch (problem) {
      setFailed(true);
      setShake(value => value + 1);
      setError(problem?.code === 'invalid_credentials' ? 'The email or password is incorrect.'
        : problem?.code === 'email_not_confirmed' ? 'Confirm your email before signing in.'
          : 'Could not sign in. Check your connection and try again.');
    }
  }

  return <form className={`card${shake ? ` shake-${shake % 2}` : ''}`} onSubmit={submit} noValidate>
    <label>Email
      <span className="field">
        <input name="email" type="email" autoComplete="username" value={values.email} onChange={change} onBlur={blur}
          aria-invalid={Boolean(errors.email) || undefined} aria-describedby={errors.email ? 'email-error' : undefined} disabled={busy} />
        {emailValid && <svg className="valid" width="20" height="20" viewBox="0 0 24 24" role="img" aria-label="Email looks valid">
          <circle cx="12" cy="12" r="10" fill="currentColor" /><path d="M7.5 12.5l3 3 6-6.5" fill="none" stroke="var(--surface)" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
        </svg>}
      </span>
      {errors.email && <span className="field-error" id="email-error">{errors.email}</span>}
    </label>
    <PasswordInput
      label="Password"
      name="password"
      autoComplete="current-password"
      value={values.password}
      onChange={change}
      onBlur={blur}
      error={errors.password}
      errorId="password-error"
      disabled={busy}
    />
    <button className="primary" disabled={busy}>{busy && <span className="spinner" aria-hidden="true" />}{busy ? 'Signing in…' : 'Sign in'}</button>
    {step !== null && <StepProgress step={step} failed={failed} />}
    {error && <p className="error" role="alert">{error}</p>}
    <button type="button" className="link" onClick={onForgot} disabled={busy}>Forgot password?</button>
  </form>;
}

function ResetRequestForm({ busy, onSubmit, onBack, messages }) {
  const [email, setEmail] = useState('');
  const [emailError, setEmailError] = useState('');

  function submit(event) {
    event.preventDefault();
    const err = validateEmail(email);
    setEmailError(err);
    if (err) {
      event.currentTarget.elements.email.focus();
      return;
    }
    onSubmit(email.trim());
  }

  return (
    <form className="card" onSubmit={submit} noValidate>
      <label>Email
        <input
          name="email"
          type="email"
          autoComplete="username"
          value={email}
          onChange={event => {
            setEmail(event.target.value);
            if (emailError) setEmailError(validateEmail(event.target.value));
          }}
          aria-invalid={Boolean(emailError) || undefined}
          aria-describedby={emailError ? 'reset-email-error' : undefined}
          disabled={busy}
        />
        {emailError && <span className="field-error" id="reset-email-error">{emailError}</span>}
      </label>
      <button className="primary" disabled={busy}>
        {busy && <span className="spinner" aria-hidden="true" />}
        {busy ? 'Sending…' : 'Send reset link'}
      </button>
      {messages}
      <button type="button" className="link" onClick={onBack} disabled={busy}>Back to sign in</button>
    </form>
  );
}

function UpdatePasswordForm({ busy, onSubmit, messages }) {
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [errors, setErrors] = useState({ password: '', confirm: '' });

  function submit(event) {
    event.preventDefault();
    const found = validatePasswordReset(password, confirm);
    setErrors(found);
    if (found.password) {
      event.currentTarget.elements.password.focus();
      return;
    }
    if (found.confirm) {
      event.currentTarget.elements.confirm.focus();
      return;
    }
    onSubmit(password);
  }

  return (
    <form className="card" onSubmit={submit} noValidate>
      <PasswordInput
        label="New password"
        name="password"
        autoComplete="new-password"
        value={password}
        onChange={event => {
          const next = event.target.value;
          setPassword(next);
          if (errors.password || errors.confirm) {
            setErrors(validatePasswordReset(next, confirm));
          }
        }}
        error={errors.password}
        errorId="new-password-error"
        disabled={busy}
      />
      <PasswordInput
        label="Confirm password"
        name="confirm"
        autoComplete="new-password"
        value={confirm}
        onChange={event => {
          const next = event.target.value;
          setConfirm(next);
          if (errors.confirm) {
            setErrors(validatePasswordReset(password, next));
          }
        }}
        error={errors.confirm}
        errorId="confirm-password-error"
        disabled={busy}
      />
      <button className="primary" disabled={busy}>
        {busy && <span className="spinner" aria-hidden="true" />}
        {busy ? 'Updating…' : 'Update password'}
      </button>
      {messages}
    </form>
  );
}

function ListingActions({ listing, review, onSubmit, busy }) {
  const [mode, setMode] = useState('idle');
  const [notes, setNotes] = useState('');
  const [noteError, setNoteError] = useState('');
  const errorId = `listing-note-error-${listing.listing_id}`;

  function reset() {
    setMode('idle');
    setNotes('');
    setNoteError('');
  }

  async function handleDecision(outcome) {
    const trimmed = notes.trim();
    if (outcome === 'rejected' && !trimmed) {
      setNoteError('Enter a reason to reject.');
      return;
    }
    setNoteError('');
    const ok = await onSubmit(listing, outcome, trimmed);
    if (ok !== false) {
      reset();
    }
  }

  if (mode === 'idle') {
    if (review === 'pending') {
      return (
        <div className="table-actions">
          <button
            type="button"
            className="primary compact"
            disabled={busy}
            aria-label={`Approve ${listing.item_name}`}
            onClick={() => onSubmit(listing, 'approved', '')}
          >
            Approve
          </button>
          <button
            type="button"
            className="danger compact"
            disabled={busy}
            aria-label={`Reject ${listing.item_name}`}
            onClick={() => { setMode('reject'); setNoteError(''); }}
          >
            Reject
          </button>
        </div>
      );
    }
    return (
      <div className="table-actions">
        <button
          type="button"
          className="quiet compact"
          disabled={busy}
          aria-label={`Change review for ${listing.item_name}`}
          onClick={() => { setMode('change'); setNoteError(''); }}
        >
          Change
        </button>
      </div>
    );
  }

  return (
    <form
      className="inline-review"
      onKeyDown={event => {
        if (event.key === 'Escape') {
          event.preventDefault();
          reset();
        }
      }}
      onSubmit={event => {
        event.preventDefault();
        handleDecision('rejected');
      }}
    >
      <input
        type="text"
        name="notes"
        placeholder={mode === 'reject' ? 'Reason for rejection (required)' : 'Note (required to reject)'}
        aria-label={`Review note for ${listing.item_name}`}
        aria-invalid={Boolean(noteError) || undefined}
        aria-describedby={noteError ? errorId : undefined}
        value={notes}
        onChange={event => {
          setNotes(event.target.value);
          if (noteError && event.target.value.trim()) setNoteError('');
        }}
        disabled={busy}
        autoFocus
      />
      {noteError && <span className="field-error" id={errorId}>{noteError}</span>}
      <div className="table-actions">
        {mode === 'change' && (
          <button
            type="button"
            className="primary compact"
            disabled={busy}
            aria-label={`Approve ${listing.item_name}`}
            onClick={() => handleDecision('approved')}
          >
            Approve
          </button>
        )}
        <button
          type="submit"
          className="danger-solid compact"
          disabled={busy}
          aria-label={`Confirm reject ${listing.item_name}`}
        >
          {mode === 'reject' ? 'Confirm reject' : 'Reject'}
        </button>
        <button
          type="button"
          className="quiet compact"
          disabled={busy}
          aria-label={`Cancel review for ${listing.item_name}`}
          onClick={reset}
        >
          Cancel
        </button>
      </div>
    </form>
  );
}

function AccountActions({ account, busy, onVerifyId, onRejectId, onToggleStatus, onToggleWebAdmin, onDeleteAccount }) {
  const [rejecting, setRejecting] = useState(false);
  const [notes, setNotes] = useState('');
  const [noteError, setNoteError] = useState('');

  const isActive = account.account_status === 'active';
  const isWebAdminRow = account.account_role === 'web_admin';
  const vStatus = account.verification_status || 'verified';
  const hasHistory =
    Number(account.listing_count || 0) > 0 ||
    Number(account.request_count || 0) > 0;
  const errorId = `id-reject-error-${account.user_id}`;

  function reset() {
    setRejecting(false);
    setNotes('');
    setNoteError('');
  }

  async function submitRejection(event) {
    event.preventDefault();
    const trimmed = notes.trim();
    if (!trimmed) {
      setNoteError('Enter a rejection reason.');
      return;
    }
    setNoteError('');
    const ok = await onRejectId(account, trimmed);
    if (ok !== false) {
      reset();
    }
  }

  if (rejecting) {
    return (
      <form
        className="inline-review"
        onKeyDown={event => {
          if (event.key === 'Escape') {
            event.preventDefault();
            reset();
          }
        }}
        onSubmit={submitRejection}
      >
        <input
          type="text"
          name="verificationNotes"
          placeholder="Reason for rejecting Barangay ID (required)"
          aria-label={`Rejection reason for ${account.full_name}'s Barangay ID`}
          aria-invalid={Boolean(noteError) || undefined}
          aria-describedby={noteError ? errorId : undefined}
          value={notes}
          onChange={event => {
            setNotes(event.target.value);
            if (noteError && event.target.value.trim()) setNoteError('');
          }}
          disabled={busy}
          autoFocus
        />
        {noteError && <span className="field-error" id={errorId}>{noteError}</span>}
        <div className="table-actions">
          <button
            type="submit"
            className="danger-solid compact"
            disabled={busy}
            aria-label={`Confirm reject Barangay ID for ${account.full_name}`}
          >
            Confirm reject
          </button>
          <button
            type="button"
            className="quiet compact"
            disabled={busy}
            aria-label={`Cancel rejecting Barangay ID for ${account.full_name}`}
            onClick={reset}
          >
            Cancel
          </button>
        </div>
      </form>
    );
  }

  return (
    <div className="table-actions">
      {vStatus !== 'verified' && (
        <button
          type="button"
          disabled={busy}
          className="compact primary"
          aria-label={`Verify Barangay ID for ${account.full_name}`}
          onClick={() => onVerifyId(account)}
        >
          Verify ID
        </button>
      )}
      {vStatus === 'pending' && (
        <button
          type="button"
          disabled={busy}
          className="compact danger"
          aria-label={`Reject Barangay ID for ${account.full_name}`}
          onClick={() => { setRejecting(true); setNoteError(''); }}
        >
          Reject ID
        </button>
      )}
      {!isWebAdminRow && (
        <button
          type="button"
          disabled={busy}
          className={`compact ${isActive ? 'quiet' : 'primary'}`}
          aria-label={`${isActive ? 'Deactivate' : 'Activate'} ${account.full_name}`}
          onClick={() => onToggleStatus(account)}
        >
          {isActive ? 'Deactivate' : 'Activate'}
        </button>
      )}
      <button
        type="button"
        disabled={busy}
        className="compact quiet"
        aria-label={isWebAdminRow ? `Revoke Web Admin from ${account.full_name}` : `Make ${account.full_name} a Web Admin`}
        onClick={() => onToggleWebAdmin(account)}
      >
        {isWebAdminRow ? 'Revoke Web Admin' : 'Make Web Admin'}
      </button>
      <button
        type="button"
        disabled={busy || hasHistory}
        title={hasHistory ? 'Deactivate instead — account has listings or booking history' : `Permanently delete ${account.full_name}`}
        className="compact danger"
        aria-label={`Delete account for ${account.full_name}`}
        onClick={() => onDeleteAccount(account)}
      >
        Delete
      </button>
    </div>
  );
}

function ResidentIdPreview({ client, account, refreshKey, disabled }) {
  const [open, setOpen] = useState(false);
  const [signedUrl, setSignedUrl] = useState('');
  const [loading, setLoading] = useState(false);
  const [failed, setFailed] = useState(false);
  const [broken, setBroken] = useState(false);
  const [retryCount, setRetryCount] = useState(0);
  const previewId = `resident-id-preview-${account.user_id}`;

  useEffect(() => {
    setSignedUrl('');
    setBroken(false);
    setFailed(false);
  }, [account.id_document_path, refreshKey]);

  useEffect(() => {
    if (!open || !account.id_document_path) return;
    let active = true;
    async function load() {
      setLoading(true);
      setFailed(false);
      setBroken(false);
      try {
        const { data, error: signError } = await client.storage
          .from('resident-ids')
          .createSignedUrl(account.id_document_path, 600);
        if (signError || !data?.signedUrl) throw signError || new Error('Missing URL');
        if (active) setSignedUrl(data.signedUrl);
      } catch {
        if (active) setFailed(true);
      } finally {
        if (active) setLoading(false);
      }
    }
    load();
    return () => { active = false; };
  }, [client, open, account.id_document_path, retryCount, refreshKey]);

  return (
    <div className="id-preview-wrap">
      <button
        type="button"
        className="compact quiet"
        disabled={disabled}
        aria-expanded={open}
        aria-controls={previewId}
        aria-label={`${open ? 'Hide' : 'View'} Barangay ID for ${account.full_name}`}
        onClick={() => setOpen(current => !current)}
      >
        {open ? 'Hide ID' : 'View ID'}
      </button>
      {open && (
        <div id={previewId} className="id-preview-card">
          {loading && <p className="muted photo-note" role="status">Loading ID photo…</p>}
          {!loading && failed && (
            <div className="photo-error">
              <p className="muted photo-note">Could not load Barangay ID photo.</p>
              <button
                type="button"
                className="compact quiet"
                onClick={() => setRetryCount(value => value + 1)}
              >
                Retry
              </button>
            </div>
          )}
          {!loading && !failed && signedUrl && (
            <>
              {broken ? (
                <p className="muted photo-note">Preview unavailable in this browser.</p>
              ) : (
                <a
                  className="id-preview-link"
                  href={signedUrl}
                  target="_blank"
                  rel="noreferrer"
                  aria-label={`Open full Barangay ID image for ${account.full_name}`}
                >
                  <img
                    src={signedUrl}
                    alt={`Barangay ID for ${account.full_name}`}
                    onError={() => setBroken(true)}
                  />
                </a>
              )}
              <a
                className="id-open-link"
                href={signedUrl}
                target="_blank"
                rel="noreferrer"
              >
                Open full image
              </a>
            </>
          )}
        </div>
      )}
    </div>
  );
}

function PhotoThumb({ photo, itemName, index }) {
  const [broken, setBroken] = useState(false);
  return (
    <a
      className="photo-link"
      href={photo.signedUrl}
      target="_blank"
      rel="noreferrer"
      aria-label={`Open ${itemName} photo ${index + 1}`}
    >
      {broken ? (
        <span className="photo-fallback">Photo unavailable</span>
      ) : (
        <img
          src={photo.signedUrl}
          alt={`${itemName} photo ${index + 1}`}
          loading="lazy"
          onError={() => setBroken(true)}
        />
      )}
    </a>
  );
}

function ListingPhotos({ client, listingId, itemName, refreshKey }) {
  const [photos, setPhotos] = useState([]);
  const [loading, setLoading] = useState(true);
  const [failed, setFailed] = useState(false);
  const [retryCount, setRetryCount] = useState(0);

  useEffect(() => {
    let active = true;
    async function load() {
      setLoading(true);
      setFailed(false);
      try {
        const bucket = client.storage.from('equipment-photos');
        const { data: files, error: listError } = await bucket.list(String(listingId));
        if (listError) throw listError;
        const paths = (files || [])
          .filter(file => file.id)
          .map(file => `${listingId}/${file.name}`);
        if (!paths.length) {
          if (active) setPhotos([]);
          return;
        }
        const { data: signed, error: signError } = await bucket.createSignedUrls(paths, 3600);
        if (signError) throw signError;
        if (active) setPhotos((signed || []).filter(item => item?.signedUrl));
      } catch {
        if (active) setFailed(true);
      } finally {
        if (active) setLoading(false);
      }
    }
    load();
    return () => { active = false; };
  }, [client, listingId, refreshKey, retryCount]);

  if (loading) return <p className="muted photo-note">Loading photos…</p>;
  if (failed) {
    return (
      <div className="photo-error">
        <p className="muted photo-note">Could not load photos.</p>
        <button type="button" className="compact quiet" onClick={() => setRetryCount(value => value + 1)}>
          Retry photos
        </button>
      </div>
    );
  }
  if (!photos.length) return <p className="muted photo-note">No photos uploaded yet.</p>;

  return (
    <div className="photo-strip">
      {photos.map((photo, index) => (
        <PhotoThumb
          key={photo.path || photo.signedUrl}
          photo={photo}
          itemName={itemName}
          index={index}
        />
      ))}
    </div>
  );
}

const ADMIN_PREFS_KEY = 'hulam_admin_prefs_v1';

function readAdminPrefs() {
  try {
    const raw = window.localStorage.getItem(ADMIN_PREFS_KEY);
    if (!raw) return {};
    return normalizeAdminPrefs(JSON.parse(raw));
  } catch {
    return {};
  }
}

function writeAdminPrefs(next) {
  try {
    window.localStorage.setItem(ADMIN_PREFS_KEY, JSON.stringify(next));
  } catch {
    // Ignore storage quota / private-mode restrictions.
  }
}

function ConfirmDialog({ dialog, busy, onConfirm, onCancel }) {
  const cancelRef = useRef(null);
  const onCancelRef = useRef(onCancel);
  onCancelRef.current = onCancel;
  const isOpen = Boolean(dialog);

  useEffect(() => {
    if (!isOpen) return;
    const previousFocus = document.activeElement;
    cancelRef.current?.focus();
    return () => {
      if (previousFocus && typeof previousFocus.focus === 'function') {
        previousFocus.focus();
      }
    };
  }, [isOpen]);

  useEffect(() => {
    if (!isOpen) return;
    function handleKeyDown(event) {
      if (event.key === 'Escape' && !busy) {
        event.preventDefault();
        onCancelRef.current();
      }
    }
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [isOpen, busy]);

  if (!dialog) return null;

  return (
    <div
      className="modal-backdrop"
      onClick={event => {
        if (event.target === event.currentTarget && !busy) onCancel();
      }}
    >
      <div
        className="modal-card confirm-modal"
        role="dialog"
        aria-modal="true"
        aria-labelledby="confirm-dialog-title"
        aria-describedby="confirm-dialog-message"
      >
        <h2 id="confirm-dialog-title">{dialog.title}</h2>
        <p id="confirm-dialog-message" className="muted">{dialog.message}</p>
        <div className="modal-actions">
          <button
            ref={cancelRef}
            type="button"
            className="quiet"
            disabled={busy}
            onClick={onCancel}
          >
            Cancel
          </button>
          <button
            type="button"
            className={dialog.tone === 'danger' ? 'danger-solid' : 'primary'}
            disabled={busy}
            onClick={onConfirm}
          >
            {busy ? 'Saving…' : dialog.confirmLabel}
          </button>
        </div>
      </div>
    </div>
  );
}

function ResidentIdPreviewModal({ preview, busy, onRetry, onClose, onVerify, onReject }) {
  const closeRef = useRef(null);
  const onCloseRef = useRef(onClose);
  onCloseRef.current = onClose;
  const [imgError, setImgError] = useState(false);
  const [rejecting, setRejecting] = useState(false);
  const [notes, setNotes] = useState('');
  const [noteError, setNoteError] = useState('');
  const isOpen = Boolean(preview);

  useEffect(() => {
    setImgError(false);
    setRejecting(false);
    setNotes('');
    setNoteError('');
  }, [preview?.account?.user_id, preview?.url]);

  useEffect(() => {
    if (!isOpen) return;
    const previousFocus = document.activeElement;
    closeRef.current?.focus();
    return () => {
      if (previousFocus && typeof previousFocus.focus === 'function') {
        previousFocus.focus();
      }
    };
  }, [isOpen]);

  useEffect(() => {
    if (!isOpen) return;
    function handleKeyDown(event) {
      if (event.key === 'Escape' && !busy) {
        event.preventDefault();
        if (rejecting) {
          setRejecting(false);
          setNoteError('');
        } else {
          onCloseRef.current();
        }
      }
    }
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [isOpen, busy, rejecting]);

  if (!preview) return null;

  const { account, url, loading, error } = preview;
  const vStatus = account.verification_status || 'verified';
  const vBadge = vStatus === 'verified' ? 'verified' : vStatus === 'rejected' ? 'rejected_id' : 'pending_id';

  async function submitReject(event) {
    event.preventDefault();
    const trimmed = notes.trim();
    if (!trimmed) {
      setNoteError('Enter a rejection reason.');
      return;
    }
    setNoteError('');
    const ok = await onReject(account, trimmed);
    if (ok !== false) onClose();
  }

  return (
    <div
      className="modal-backdrop"
      onClick={event => {
        if (event.target === event.currentTarget && !busy) onClose();
      }}
    >
      <div
        className="modal-card id-preview-modal"
        role="dialog"
        aria-modal="true"
        aria-labelledby="id-preview-title"
      >
        <div className="modal-header">
          <div>
            <h2 id="id-preview-title">{account.full_name} · Barangay ID</h2>
            <div className="modal-meta">
              <span className="muted">User #{account.user_id}</span>
              <Badge value={vBadge} />
            </div>
          </div>
          <button
            ref={closeRef}
            type="button"
            className="quiet compact"
            disabled={busy}
            aria-label="Close Barangay ID preview"
            onClick={onClose}
          >
            Close
          </button>
        </div>

        {account.verification_notes && (
          <p className="muted modal-note">Current note: {account.verification_notes}</p>
        )}

        <div className="id-preview-frame">
          {loading && (
            <div className="id-preview-state" role="status">
              <span className="spinner" aria-hidden="true" />
              <span>Loading Barangay ID photo…</span>
            </div>
          )}
          {!loading && (error || imgError) && (
            <div className="id-preview-state">
              <p className="muted">Could not load Barangay ID photo.</p>
              <button type="button" className="primary compact" disabled={busy} onClick={onRetry}>
                Retry
              </button>
            </div>
          )}
          {!loading && !error && !imgError && url && (
            <img
              src={url}
              alt={`${account.full_name}'s Barangay 10 ID`}
              className="id-preview-img"
              onError={() => setImgError(true)}
            />
          )}
        </div>

        {!loading && !error && url && (
          <div className="id-preview-link-row">
            <a href={url} target="_blank" rel="noreferrer" className="link-inline">
              Open full size in new tab
            </a>
          </div>
        )}

        {rejecting ? (
          <form className="modal-reject-form" onSubmit={submitReject}>
            <label htmlFor="modal-id-reject-notes">Reason for rejecting Barangay ID</label>
            <input
              id="modal-id-reject-notes"
              type="text"
              placeholder="e.g., Photo is blurry or address is outside Barangay 10"
              aria-invalid={Boolean(noteError) || undefined}
              aria-describedby={noteError ? 'modal-id-reject-error' : undefined}
              value={notes}
              onChange={event => {
                setNotes(event.target.value);
                if (noteError && event.target.value.trim()) setNoteError('');
              }}
              disabled={busy}
              autoFocus
            />
            {noteError && <span className="field-error" id="modal-id-reject-error">{noteError}</span>}
            <div className="modal-actions">
              <button
                type="button"
                className="quiet"
                disabled={busy}
                onClick={() => { setRejecting(false); setNoteError(''); }}
              >
                Back
              </button>
              <button type="submit" className="danger-solid" disabled={busy}>
                {busy ? 'Rejecting…' : 'Confirm reject'}
              </button>
            </div>
          </form>
        ) : (
          <div className="modal-actions">
            {vStatus === 'pending' && (
              <button
                type="button"
                className="danger"
                disabled={busy}
                onClick={() => { setRejecting(true); setNoteError(''); }}
              >
                Reject ID
              </button>
            )}
            {vStatus !== 'verified' && (
              <button
                type="button"
                className="primary"
                disabled={busy}
                onClick={async () => {
                  const ok = await onVerify(account);
                  if (ok !== false) onClose();
                }}
              >
                {busy ? 'Verifying…' : 'Verify ID'}
              </button>
            )}
          </div>
        )}
      </div>
    </div>
  );
}

function StatusAlert({ kind, children }) {
  return (
    <p className={kind} role={kind === 'error' ? 'alert' : 'status'}>
      {kind === 'error' ? (
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <circle cx="12" cy="12" r="10" /><path d="M12 8v4" /><path d="M12 16h.01" />
        </svg>
      ) : (
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <circle cx="12" cy="12" r="10" /><path d="m9 12 2 2 4-4" />
        </svg>
      )}
      <span>{children}</span>
    </p>
  );
}

function App() {
  const initialPrefs = readAdminPrefs();
  const [requestReset, setRequestReset] = useState(false);
  const [recovering, setRecovering] = useState(false);
  const [notice, setNotice] = useState('');
  const [session, setSession] = useState(null);
  const [administrator, setAdministrator] = useState(null);
  const [checking, setChecking] = useState(true);
  const [section, setSection] = useState(initialPrefs.section || 'accounts');
  const [listingFilter, setListingFilter] = useState(initialPrefs.listingFilter || 'pending');
  const [accountFilter, setAccountFilter] = useState(initialPrefs.accountFilter || 'all');
  const [txFilter, setTxFilter] = useState(initialPrefs.txFilter || 'all');
  const [searchQuery, setSearchQuery] = useState('');
  const [categoryNames, setCategoryNames] = useState({});
  const [feeSummary, setFeeSummary] = useState(null);
  const [rows, setRows] = useState([]);
  const [page, setPage] = useState(0);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [refresh, setRefresh] = useState(0);
  const [confirmDialog, setConfirmDialog] = useState(null);
  const [idPreview, setIdPreview] = useState(null);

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
    client.from('user_accounts').select('user_id, full_name, account_role')
      .eq('auth_user_id', session.user.id).in('account_role', ['administrator', 'web_admin'])
      .eq('account_status', 'active').maybeSingle().then(({ data, error }) => {
        if (!active) return;
        setAdministrator(data);
        if (data && data.account_role !== 'administrator') {
          setSection(current => (current === 'accounts' ? 'listings' : current));
        }
        setChecking(false);
        setError(error ? 'Could not verify administrator access. Sign in again.' : '');
      });
    return () => { active = false; };
  }, [session, recovering]);

  useEffect(() => {
    if (!administrator) return;
    if (section === 'accounts' && administrator.account_role !== 'administrator') return;
    let active = true;
    setBusy(true);
    setError('');
    let query;
    if (section === 'accounts') {
      query = client.rpc('admin_list_resident_accounts', {
        page_limit: BATCH_SIZE,
        page_offset: 0,
      });
    } else if (section === 'listings') {
      query = client.from('equipment_listings')
        .select('listing_id, category_id, item_name, description, offer_type, rental_rate, rate_unit, listing_status, owner:user_accounts(full_name), listing_reviews(review_outcome, notes)')
        .order('listing_id', { ascending: false })
        .order('reviewed_at', { referencedTable: 'listing_reviews', ascending: false })
        .order('review_id', { referencedTable: 'listing_reviews', ascending: false })
        .limit(1, { referencedTable: 'listing_reviews' })
        .range(0, BATCH_SIZE - 1);
      client.from('equipment_categories').select('category_id, category_name')
        .then(({ data }) => {
          if (!active || !Array.isArray(data)) return;
          const names = {};
          for (const item of data) {
            if (item.category_id != null && item.category_name) {
              names[item.category_id] = item.category_name;
            }
          }
          setCategoryNames(names);
        }, () => {});
    } else {
      query = client.from('equipment_transactions')
        .select('transaction_id, transaction_status, deposit_confirmed_at, return_due_at, released_at, returned_at, agreed_rental_fee, service_fee, payment_method, payment_status, paid_at, equipment_requests(requested_start_date, requested_end_date, request_type, requester:user_accounts(full_name), equipment_listings(item_name, owner:user_accounts(full_name)))')
        .order('transaction_id', { ascending: false })
        .range(0, BATCH_SIZE - 1);
      client.rpc('admin_service_fee_summary').then(({ data }) => {
        if (!active) return;
        const row = Array.isArray(data) ? data[0] : data;
        setFeeSummary(row || null);
      }, () => {});
    }
    query.then(({ data, error }) => {
      if (!active) return;
      setRows(data || []);
      setError(error ? 'Could not load records. Use Refresh to try again.' : '');
      setBusy(false);
    });
    return () => { active = false; };
  }, [administrator, section, refresh]);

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

  useEffect(() => {
    writeAdminPrefs({ section, listingFilter, accountFilter, txFilter });
  }, [section, listingFilter, accountFilter, txFilter]);

  function changeSection(name) {
    if (name === section) return;
    setRows([]);
    setNotice('');
    setSearchQuery('');
    setSection(name);
    setPage(0);
  }

  async function sendReset(email) {
    await perform(() => client.auth.resetPasswordForEmail(email, {
      redirectTo: new URL(window.location.pathname, window.location.origin).href,
    }), 'If the email matches an account, check your inbox for a reset link.');
  }

  async function savePassword(password) {
    await perform(async () => {
      const result = await client.auth.updateUser({ password });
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
    setConfirmDialog({
      ...buildAccountConfirmConfig('toggleStatus', account),
      onConfirm: async () => {
        const ok = await perform(() => client.rpc('set_resident_account_status', {
          target_user_id: account.user_id, new_status: deactivate ? 'inactive' : 'active',
        }), `${account.full_name} is now ${deactivate ? 'inactive' : 'active'}.`);
        if (ok) setConfirmDialog(null);
      },
    });
  }

  function deleteAccount(account) {
    setConfirmDialog({
      title: `Delete ${account.full_name}?`,
      description: `This permanently deletes ${account.full_name}${account.email ? ` (${account.email})` : ''} from HULAM and Supabase Auth. Only accounts with no listings or booking history can be deleted.`,
      confirmLabel: 'Delete permanently',
      danger: true,
      onConfirm: async () => {
        const ok = await perform(
          () => client.rpc('admin_delete_resident_account', { target_user_id: account.user_id }),
          `${account.full_name} was permanently deleted.`,
        );
        if (ok) setConfirmDialog(null);
      },
    });
  }

  function toggleWebAdmin(account) {
    const makeWebAdmin = account.account_role !== 'web_admin';
    setConfirmDialog({
      ...buildAccountConfirmConfig('toggleWebAdmin', account),
      onConfirm: async () => {
        const ok = await perform(() => client.rpc('set_resident_web_admin_role', {
          target_user_id: account.user_id, make_web_admin: makeWebAdmin,
        }), makeWebAdmin ? `${account.full_name} is now a Web Admin.` : `${account.full_name} is now a Resident.`);
        if (ok) setConfirmDialog(null);
      },
    });
  }

  function verifyResidentId(account) {
    if (!window.confirm(`Verify ${account.full_name} as a Barangay 10 resident?`)) {
      return;
    }
    perform(() => client.rpc('review_resident_verification', {
      target_user_id: account.user_id,
      decision: 'verified',
      notes: null,
    }), `${account.full_name}'s Barangay ID is now verified.`);
  }

  function verifyResidentId(account) {
    setConfirmDialog({
      ...buildAccountConfirmConfig('verifyId', account),
      onConfirm: async () => {
        const ok = await verifyResidentIdDirect(account);
        if (ok) setConfirmDialog(null);
      },
    });
  }

  function rejectResidentId(account, notes) {
    const trimmed = notes.trim();
    if (!trimmed) {
      setError('A rejection reason is required to reject a Barangay ID.');
      return Promise.resolve(false);
    }
    return perform(() => client.rpc('review_resident_verification', {
      target_user_id: account.user_id,
      decision: 'rejected',
      notes: trimmed,
    }), `${account.full_name}'s Barangay ID was rejected.`);
  }

  function submitReview(listing, outcome, notes) {
    return perform(() => client.from('listing_reviews').insert({
      listing_id: listing.listing_id, administrator_id: administrator.user_id, review_outcome: outcome, notes: notes || null,
    }), `${listing.item_name} ${outcome === 'approved' ? 'approved and published' : 'rejected'}.`);
  }

  const messages = <>
    {notice && <StatusAlert kind="flash">{notice}</StatusAlert>}
    {error && <StatusAlert kind="error">{error}</StatusAlert>}
  </>;

  if (!client) return <main className="login"><BrandMark /><h1>HULAM administration</h1><p>Configure the Supabase URL and publishable key to start the dashboard.</p></main>;

  if (recovering && session) return <main className="login">
    <BrandMark /><h1>Choose a new password</h1>
    <UpdatePasswordForm busy={busy} onSubmit={savePassword} messages={messages} />
  </main>;

  if (checking) return <main className="login" role="status"><BrandMark /><p>Checking your session…</p></main>;

  if (!session && requestReset) return <main className="login">
    <BrandMark /><h1>Reset your password</h1>
    <ResetRequestForm
      busy={busy}
      onSubmit={sendReset}
      onBack={() => { setRequestReset(false); setError(''); setNotice(''); }}
      messages={messages}
    />
  </main>;

  if (!session) return <main className="login">
    <BrandMark /><h1>HULAM administration</h1>
    {messages}
    <LoginForm client={client} onForgot={() => { setRequestReset(true); setError(''); setNotice(''); }} />
  </main>;

  if (!administrator) return <main className="login">
    <BrandMark /><h1>Administrator access required</h1>
    <div className="card"><p>This account does not have active administrator access.</p>
      <button onClick={() => client.auth.signOut()}>Sign out</button>{messages}</div>
  </main>;

  const isSystemAdmin = canManageAccounts(administrator.account_role);
  const visibleSections = isSystemAdmin ? SECTIONS : SECTIONS.filter(item => item.id !== 'accounts');

  const pendingIdCount = section === 'accounts'
    ? rows.filter(row => row.verification_status === 'pending').length : 0;
  const webAdminCount = section === 'accounts' ? rows.filter(row => row.account_role === 'web_admin').length : 0;
  const activeAccounts = section === 'accounts' ? rows.filter(row => row.account_status === 'active').length : 0;
  const inactiveAccounts = section === 'accounts' ? rows.length - activeAccounts : 0;
  const accountRows = section === 'accounts'
    ? searchAccounts(filterAccounts(rows, accountFilter), searchQuery)
    : rows;

  const pendingCount = section === 'listings' ? rows.filter(row => reviewOf(row) === 'pending').length : 0;
  const approvedCount = section === 'listings' ? rows.filter(row => reviewOf(row) === 'approved').length : 0;
  const rejectedCount = section === 'listings' ? rows.filter(row => reviewOf(row) === 'rejected').length : 0;
  const baseListings = section === 'listings'
    ? filterListings(rows, listingFilter)
    : rows;
  const listingRows = section === 'listings'
    ? searchListings(baseListings, searchQuery, categoryNames)
    : rows;

  const txAttentionCount = section === 'transactions' ? rows.filter(row => row.transaction_status !== 'returned').length : 0;
  const txOverdueCount = section === 'transactions' ? rows.filter(row => isTransactionOverdue(row)).length : 0;
  const txUnpaidCount = section === 'transactions' ? filterTransactions(rows, 'unpaid').length : 0;
  const txCompletedCount = section === 'transactions' ? rows.length - txAttentionCount : 0;
  const txRows = section === 'transactions'
    ? searchTransactions(filterTransactions(rows, txFilter), searchQuery)
    : rows;

  function downloadCsv(filenamePrefix, csv, noticeLabel) {
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
    const blobUrl = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = blobUrl;
    link.download = `${filenamePrefix}-${new Date().toISOString().slice(0, 10)}.csv`;
    document.body.appendChild(link);
    link.click();
    link.remove();
    URL.revokeObjectURL(blobUrl);
    setNotice(noticeLabel);
  }

  function exportAccountsCsv() {
    downloadCsv(
      'hulam-accounts',
      buildAccountsCsv(accountRows),
      `Exported ${accountRows.length} account${accountRows.length === 1 ? '' : 's'} to CSV.`,
    );
  }

  function exportListingsCsv() {
    downloadCsv(
      'hulam-listings',
      buildListingsCsv(listingRows, categoryNames),
      `Exported ${listingRows.length} listing${listingRows.length === 1 ? '' : 's'} to CSV.`,
    );
  }

  function exportTransactionsCsv() {
    downloadCsv(
      'hulam-transactions',
      buildTransactionsCsv(txRows),
      `Exported ${txRows.length} transaction${txRows.length === 1 ? '' : 's'} to CSV.`,
    );
  }

  const filteredRows = section === 'listings'
    ? listingRows
    : section === 'accounts'
      ? accountRows
      : txRows;
  const {
    items: shown,
    page: currentPage,
    totalPages,
    hasNext,
  } = paginateRows(filteredRows, page, PAGE_SIZE);
  const fallbackLedger = section === 'transactions' ? summarizeTransactionsLedger(rows) : null;
  const filteredLedger = section === 'transactions' ? summarizeTransactionsLedger(txRows) : null;
  const activeSummary = feeSummary
    ? {
        collectedServiceFees: Number(feeSummary.collected_service_fees || 0),
        pendingServiceFees: Number(feeSummary.pending_service_fees || 0),
        paidRentalVolume: Number(feeSummary.paid_rental_volume || 0),
        paidTransactionCount: feeSummary.paid_transaction_count || 0,
      }
    : fallbackLedger;

  const trimmedSearch = searchQuery.trim();
  const hasActiveFilters = Boolean(trimmedSearch) || (
    section === 'accounts'
      ? accountFilter !== 'all'
      : section === 'listings'
        ? listingFilter !== 'pending'
        : txFilter !== 'all'
  );
  const searchMeta = {
    accounts: { label: 'Search accounts', placeholder: 'Search name, #ID, role, or ID status…' },
    listings: { label: 'Search listings', placeholder: 'Search equipment, owner, category, or #ID…' },
    transactions: { label: 'Search transactions', placeholder: 'Search #ref, equipment, borrower, or owner…' },
  }[section];
  const emptyText = trimmedSearch
    ? `No ${section} match "${trimmedSearch}".`
    : {
        accounts: accountFilter === 'all'
          ? 'No resident or web admin accounts yet.'
          : accountFilter === 'web_admin'
            ? 'No web admin accounts.'
            : accountFilter === 'pending_id'
              ? 'No accounts with pending Barangay IDs.'
              : `No ${accountFilter} accounts.`,
        listings: listingFilter === 'pending'
          ? 'No listings are waiting for review.'
          : listingFilter === 'approved'
            ? 'No approved listings yet.'
            : listingFilter === 'rejected'
              ? 'No rejected listings.'
              : 'No listings yet.',
        transactions: txFilter === 'all' ? 'No transactions yet.' : 'No matching transactions.',
      }[section];

  function clearFilters() {
    setSearchQuery('');
    setPage(0);
    if (section === 'accounts') setAccountFilter('all');
    else if (section === 'listings') setListingFilter('pending');
    else setTxFilter('all');
  }

  return <><a className="skip-link" href="#records">Skip to records</a><main>
    <header className="topbar">
      <div className="brand"><BrandMark size={44} /><div><h1>HULAM Admin</h1><p>Signed in as {administrator.full_name} · {isSystemAdmin ? 'System Admin' : 'Web Admin'}</p></div></div>
      <button onClick={() => perform(() => client.auth.signOut())} disabled={busy}>Sign out</button>
    </header>

    <div className="toolbar">
      <nav aria-label="Administration" className="tabs">
        {visibleSections.map(({ id, label }) => <button key={id} aria-current={section === id ? 'page' : undefined}
          onClick={() => changeSection(id)} disabled={busy}>{label}</button>)}
      </nav>
      <button onClick={() => { setNotice(''); setRefresh(value => value + 1); }} disabled={busy}>Refresh</button>
    </div>

    {section === 'accounts' && isSystemAdmin && <div className="row">
      <div className="segmented" role="group" aria-label="Filter accounts">
        <button aria-pressed={accountFilter === 'all'} onClick={() => { setAccountFilter('all'); setPage(0); }}>
          All{busy ? '' : ` (${rows.length})`}</button>
        <button aria-pressed={accountFilter === 'pending_id'} onClick={() => { setAccountFilter('pending_id'); setPage(0); }}>
          ID Pending{busy ? '' : ` (${pendingIdCount})`}</button>
        <button aria-pressed={accountFilter === 'web_admin'} onClick={() => { setAccountFilter('web_admin'); setPage(0); }}>
          Web Admins{busy ? '' : ` (${webAdminCount})`}</button>
        <button aria-pressed={accountFilter === 'active'} onClick={() => { setAccountFilter('active'); setPage(0); }}>
          Active{busy ? '' : ` (${activeAccounts})`}</button>
        <button aria-pressed={accountFilter === 'inactive'} onClick={() => { setAccountFilter('inactive'); setPage(0); }}>
          Inactive{busy ? '' : ` (${inactiveAccounts})`}</button>
      </div>
      {accountRows.length > 0 && (
        <button type="button" className="compact quiet" disabled={busy} onClick={exportAccountsCsv}>
          Export CSV
        </button>
      )}
    </div>}

    {section === 'listings' && <div className="row">
      <div className="segmented" role="group" aria-label="Show listings">
        <button aria-pressed={listingFilter === 'pending'} onClick={() => { setListingFilter('pending'); setPage(0); }}>
          Needs review{busy ? '' : ` (${pendingCount})`}</button>
        <button aria-pressed={listingFilter === 'approved'} onClick={() => { setListingFilter('approved'); setPage(0); }}>
          Approved{busy ? '' : ` (${approvedCount})`}</button>
        <button aria-pressed={listingFilter === 'rejected'} onClick={() => { setListingFilter('rejected'); setPage(0); }}>
          Rejected{busy ? '' : ` (${rejectedCount})`}</button>
        <button aria-pressed={listingFilter === 'all'} onClick={() => { setListingFilter('all'); setPage(0); }}>
          All listings{busy ? '' : ` (${rows.length})`}</button>
      </div>
      {listingRows.length > 0 && (
        <button type="button" className="compact quiet" disabled={busy} onClick={exportListingsCsv}>
          Export CSV
        </button>
      )}
    </div>}

    {section === 'transactions' && <div className="row">
      <div className="segmented" role="group" aria-label="Filter transactions">
        <button aria-pressed={txFilter === 'all'} onClick={() => { setTxFilter('all'); setPage(0); }}>
          All{busy ? '' : ` (${rows.length})`}</button>
        <button aria-pressed={txFilter === 'attention'} onClick={() => { setTxFilter('attention'); setPage(0); }}>
          Needs attention{busy ? '' : ` (${txAttentionCount})`}</button>
        <button aria-pressed={txFilter === 'overdue'} onClick={() => { setTxFilter('overdue'); setPage(0); }}>
          Overdue{busy ? '' : ` (${txOverdueCount})`}</button>
        <button aria-pressed={txFilter === 'unpaid'} onClick={() => { setTxFilter('unpaid'); setPage(0); }}>
          Unpaid{busy ? '' : ` (${txUnpaidCount})`}</button>
        <button aria-pressed={txFilter === 'completed'} onClick={() => { setTxFilter('completed'); setPage(0); }}>
          Completed{busy ? '' : ` (${txCompletedCount})`}</button>
      </div>
      {txRows.length > 0 && (
        <button type="button" className="compact quiet" disabled={busy} onClick={exportTransactionsCsv}>
          Export CSV
        </button>
      )}
    </div>}

    <div className="search-row">
      <label className="sr-only" htmlFor="admin-search">{searchMeta.label}</label>
      <div className="search-field">
        <svg className="search-icon" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <circle cx="11" cy="11" r="8" /><path d="m21 21-4.3-4.3" />
        </svg>
        <input
          id="admin-search"
          type="search"
          value={searchQuery}
          placeholder={searchMeta.placeholder}
          onChange={event => {
            setSearchQuery(event.target.value);
            setPage(0);
          }}
        />
        {searchQuery && (
          <button
            type="button"
            className="quiet compact search-clear"
            aria-label="Clear search"
            onClick={() => {
              setSearchQuery('');
              setPage(0);
            }}
          >
            Clear
          </button>
        )}
      </div>
      {!busy && trimmedSearch && (
        <span className="muted search-count" role="status">
          {filteredRows.length} result{filteredRows.length === 1 ? '' : 's'}
        </span>
      )}
    </div>

    {messages}

    {section === 'transactions' && activeSummary && (rows.length > 0 || feeSummary) && <div className="kpi-strip" aria-label="Platform service fee summary">
      <div className="kpi-box">
        <div className="kpi-label">Maintainer fees collected</div>
        <div className="kpi-value accent">{peso.format(activeSummary.collectedServiceFees)}</div>
      </div>
      <div className="kpi-box">
        <div className="kpi-label">Pending service fees</div>
        <div className="kpi-value">{peso.format(activeSummary.pendingServiceFees)}</div>
      </div>
      <div className="kpi-box">
        <div className="kpi-label">Paid rental volume</div>
        <div className="kpi-value">{peso.format(activeSummary.paidRentalVolume)}</div>
      </div>
      <div className="kpi-box">
        <div className="kpi-label">Paid via PayMongo</div>
        <div className="kpi-value">{activeSummary.paidTransactionCount}</div>
      </div>
    </div>}

    {section === 'transactions' && (txFilter !== 'all' || trimmedSearch) && txRows.length > 0 && filteredLedger && (
      <p className="ledger-filter-summary" role="status">
        <strong>Filtered ledger:</strong> {filteredLedger.count} transaction{filteredLedger.count === 1 ? '' : 's'} ·{' '}
        {peso.format(filteredLedger.totalRentalVolume)} rental volume ·{' '}
        {peso.format(filteredLedger.totalServiceFees)} maintainer fees
        {filteredLedger.overdueCount > 0 ? ` · ${filteredLedger.overdueCount} overdue` : ''}
      </p>
    )}

    <section id="records" tabIndex={-1} aria-label={`${section} records`} aria-busy={busy || undefined}>
      {busy && <p role="status" className="sr-only">Loading…</p>}
      {busy && !shown.length && <div className="list-surface" aria-hidden="true">
        {[0, 1, 2, 3].map(key => <div key={key} className="skeleton-row"><span /><span /><span /></div>)}
      </div>}
      {!busy && error && !shown.length && <div className="empty">
        <svg width="40" height="40" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <circle cx="12" cy="12" r="10" /><path d="M12 8v4" /><path d="M12 16h.01" />
        </svg>
        <p>Could not load {section} right now.</p>
        <button type="button" className="primary compact" onClick={() => { setNotice(''); setRefresh(value => value + 1); }}>
          Retry
        </button>
      </div>}
      {!busy && !error && !shown.length && <div className="empty">
        <svg width="40" height="40" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M4 7h16M4 12h16M4 17h10" />
        </svg>
        <p>{emptyText}</p>
        {hasActiveFilters && (
          <button type="button" className="quiet compact" onClick={clearFilters}>
            Clear search &amp; filters
          </button>
        )}
      </div>}

      {shown.length > 0 && section === 'accounts' && isSystemAdmin && <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>User</th>
              <th>Role</th>
              <th>Barangay ID</th>
              <th>Status</th>
              <th className="num">Actions</th>
            </tr>
          </thead>
          <tbody>
            {shown.map(row => {
              const vStatus = row.verification_status || 'verified';
              const vBadge = vStatus === 'verified' ? 'verified' : vStatus === 'rejected' ? 'rejected_id' : 'pending_id';
              return (
                <tr key={row.user_id}>
                  <td data-label="User">
                    <div className="cell-title">{row.full_name}</div>
                    {row.email && <div className="cell-sub">{row.email}</div>}
                    <div className="cell-sub">
                      ID #{row.user_id}
                      {row.listing_count != null && ` · ${row.listing_count} listings · ${row.request_count ?? 0} requests`}
                    </div>
                  </td>
                  <td data-label="Role"><Badge value={row.account_role} /></td>
                  <td data-label="Barangay ID">
                    <div className="cell-stack">
                      <div><Badge value={vBadge} /></div>
                      {row.id_document_path && (
                        <ResidentIdPreview
                          client={client}
                          account={row}
                          refreshKey={refresh}
                          disabled={busy}
                        />
                      )}
                      {row.verification_notes && <span className="muted">Note: {row.verification_notes}</span>}
                    </div>
                  </td>
                  <td data-label="Status"><Badge value={row.account_status} /></td>
                  <td data-label="Actions" className="num">
                    <AccountActions
                      account={row}
                      busy={busy}
                      onVerifyId={verifyResidentId}
                      onRejectId={rejectResidentId}
                      onToggleStatus={toggleAccount}
                      onToggleWebAdmin={toggleWebAdmin}
                      onDeleteAccount={deleteAccount}
                    />
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>}

      {shown.length > 0 && section === 'listings' && <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Equipment</th>
              <th>Owner &amp; category</th>
              <th>Offer</th>
              <th>Status</th>
              <th className="num">Action</th>
            </tr>
          </thead>
          <tbody>
            {shown.map(row => {
              const review = reviewOf(row);
              const notes = row.listing_reviews?.[0]?.notes;
              const categoryName = categoryNames[row.category_id];
              return (
                <tr key={row.listing_id}>
                  <td data-label="Equipment">
                    <div className="cell-title">{row.item_name}</div>
                    {row.description && <div className="cell-sub">{row.description}</div>}
                    <div className="listing-thumb-row">
                      <ListingPhotos
                        client={client}
                        listingId={row.listing_id}
                        itemName={row.item_name}
                        refreshKey={refresh}
                      />
                    </div>
                  </td>
                  <td data-label="Owner">
                    <div className="cell-stack">
                      <span>{row.owner?.full_name || 'Unknown'}</span>
                      {categoryName && <span className="muted">{categoryName}</span>}
                      <span className="muted">{row.listing_status === 'active' ? 'Listing active' : 'Hidden by owner'}</span>
                    </div>
                  </td>
                  <td data-label="Offer"><strong>{offerLabel(row)}</strong></td>
                  <td data-label="Status">
                    <div className="cell-stack">
                      <div><Badge value={review} /></div>
                      {notes && <span className="muted">Note: {notes}</span>}
                    </div>
                  </td>
                  <td data-label="Action" className="num">
                    <ListingActions listing={row} review={review} onSubmit={submitReview} busy={busy} />
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>}

      {shown.length > 0 && section === 'transactions' && <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Ref</th>
              <th>Equipment &amp; fees</th>
              <th>Borrower &amp; owner</th>
              <th>Schedule &amp; due</th>
              <th>PayMongo &amp; milestones</th>
              <th>Status</th>
            </tr>
          </thead>
          <tbody>
            {shown.map(row => {
              const request = row.equipment_requests || {};
              const listing = request.equipment_listings || {};
              const pastDue = row.return_due_at ? new Date(row.return_due_at) < new Date() : false;
              const overdue = isTransactionOverdue(row);
              const expiredPickup = row.transaction_status === 'awaiting_release' && pastDue;
              const serviceFee = Number(row.service_fee || 0);
              const paymentStatus = row.payment_status || (request.request_type === 'rent' ? 'unpaid' : 'waived');
              return (
                <tr key={row.transaction_id}>
                  <td data-label="Ref" className="muted">#{row.transaction_id}</td>
                  <td data-label="Equipment">
                    <div className="cell-title">{listing.item_name || 'Equipment'}</div>
                    <div className="cell-sub">{request.request_type === 'rent' ? 'Rental' : 'Borrowing'}</div>
                    {row.agreed_rental_fee != null && <div className="fee">Rent {peso.format(row.agreed_rental_fee)}</div>}
                    {serviceFee > 0 && <div className="cell-sub">Maintainer fee: {peso.format(serviceFee)} (5%, min ₱10)</div>}
                  </td>
                  <td data-label="Parties">
                    <div className="cell-stack">
                      <span><strong>Borrower:</strong> {request.requester?.full_name || 'Borrower'}</span>
                      <span><strong>Owner:</strong> {listing.owner?.full_name || 'Owner'}</span>
                    </div>
                  </td>
                  <td data-label="Schedule">
                    <div className="cell-stack">
                      {request.requested_start_date && <span>{dateRange(request.requested_start_date, request.requested_end_date)}</span>}
                      <span className="muted">Due {manila(row.return_due_at)}{expiredPickup ? ' (window passed)' : ''}</span>
                    </div>
                  </td>
                  <td data-label="Payment">
                    <div className="cell-stack muted">
                      <div><Badge value={paymentStatus} /></div>
                      {row.paid_at && <span>Paid: {manila(row.paid_at)}</span>}
                      <span>Deposit: {row.deposit_confirmed_at ? `Confirmed ${manila(row.deposit_confirmed_at)}` : 'Not confirmed yet'}</span>
                      {row.released_at && <span>Picked up: {manila(row.released_at)}</span>}
                      {row.returned_at && <span>Returned: {manila(row.returned_at)}</span>}
                    </div>
                  </td>
                  <td data-label="Status"><Badge value={overdue ? 'overdue' : row.transaction_status} /></td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>}

      {section === 'transactions' && shown.length > 0 && <p className="timezone-note">All timestamps shown in Asia/Manila.</p>}
      {!busy && rows.length >= BATCH_SIZE && (
        <p className="timezone-note" role="status">
          Showing the latest {BATCH_SIZE} {section} records. Narrow search or filters to inspect specific entries.
        </p>
      )}

      {(currentPage > 0 || hasNext) && <nav className="pagination" aria-label="Pagination">
        <button type="button" disabled={busy || currentPage === 0} onClick={() => setPage(value => Math.max(0, value - 1))}>Previous</button>
        <span aria-live="polite">Page {currentPage + 1} of {totalPages}</span>
        <button type="button" disabled={busy || !hasNext} onClick={() => setPage(value => value + 1)}>Next</button>
      </nav>}
    </section>
  </main>
  <ConfirmDialog
    dialog={confirmDialog}
    busy={busy}
    onCancel={() => setConfirmDialog(null)}
    onConfirm={() => confirmDialog?.onConfirm()}
  />
  <ResidentIdPreviewModal
    preview={idPreview}
    busy={busy}
    onClose={() => setIdPreview(null)}
    onRetry={() => idPreview && loadResidentIdPreview(idPreview.account)}
    onVerify={verifyResidentIdDirect}
    onReject={rejectResidentId}
  />
  </>;
}

createRoot(document.getElementById('root')).render(<App />);
