import React, { useEffect, useRef, useState } from 'react';
import { Badge } from './SharedUi.jsx';

export function ResidentIdPreviewModal({
  preview,
  busy,
  canDecide = true,
  onRetry,
  onClose,
  onVerify,
  onReject,
}) {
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

        {!canDecide ? (
          <p className="muted modal-note">
            Already verified. Only System Administrators can revoke a verified Barangay ID.
          </p>
        ) : rejecting ? (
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
            {(vStatus === 'pending' || vStatus === 'verified') && (
              <button
                type="button"
                className="danger"
                disabled={busy}
                onClick={() => { setRejecting(true); setNoteError(''); }}
              >
                {vStatus === 'verified' ? 'Revoke / Reject ID' : 'Reject ID'}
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
