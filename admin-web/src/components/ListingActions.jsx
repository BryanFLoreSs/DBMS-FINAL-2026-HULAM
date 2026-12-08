import React, { useRef, useState } from 'react';
import { AnchoredPopover } from './SharedUi.jsx';

export function ListingActions({ listing, review, onSubmit, busy }) {
  const [mode, setMode] = useState(null); // null | 'reject' | 'note'
  const [notes, setNotes] = useState(review?.notes || '');
  const [noteError, setNoteError] = useState('');
  const rejectBtnRef = useRef(null);
  const noteBtnRef = useRef(null);

  function reset() {
    setMode(null);
    setNoteError('');
    setNotes(review?.notes || '');
  }

  async function handleDecision(outcome) {
    const trimmed = notes.trim();
    if (outcome === 'rejected' && !trimmed) {
      setNoteError('Enter a reason to reject.');
      return;
    }
    setNoteError('');
    const ok = await onSubmit(listing, outcome, trimmed);
    if (ok !== false) setMode(null);
  }

  const outcome = review?.review_outcome || 'pending';

  return (
    <div className="review">
      <div className="actions">
        {outcome !== 'approved' && (
          <button
            type="button"
            className="primary compact"
            disabled={busy}
            onClick={() => handleDecision('approved')}
          >
            Approve
          </button>
        )}
        <button
          ref={rejectBtnRef}
          type="button"
          className="danger compact"
          disabled={busy}
          aria-expanded={mode === 'reject'}
          onClick={() => {
            setNotes(review?.notes || '');
            setNoteError('');
            setMode(current => (current === 'reject' ? null : 'reject'));
          }}
        >
          {outcome === 'rejected' ? 'Update rejection' : 'Reject'}
        </button>
        {outcome !== 'pending' && (
          <button
            ref={noteBtnRef}
            type="button"
            className="quiet compact"
            disabled={busy}
            aria-expanded={mode === 'note'}
            onClick={() => {
              setNotes(review?.notes || '');
              setNoteError('');
              setMode(current => (current === 'note' ? null : 'note'));
            }}
          >
            {review?.notes ? 'Edit note' : 'Add note'}
          </button>
        )}
      </div>

      <AnchoredPopover
        anchorRef={rejectBtnRef}
        open={mode === 'reject'}
        onClose={reset}
        label={`Reject ${listing.item_name}`}
      >
        <form
          className="popover-form"
          onSubmit={event => {
            event.preventDefault();
            handleDecision('rejected');
          }}
        >
          <label htmlFor={`reject-${listing.listing_id}`}>Reason for rejection</label>
          <input
            id={`reject-${listing.listing_id}`}
            type="text"
            placeholder="e.g., Missing clear photos or unsafe item"
            value={notes}
            onChange={event => {
              setNotes(event.target.value);
              if (noteError && event.target.value.trim()) setNoteError('');
            }}
            disabled={busy}
            autoFocus
          />
          {noteError && <span className="field-error">{noteError}</span>}
          <div className="popover-actions">
            <button type="button" className="quiet compact" disabled={busy} onClick={reset}>Cancel</button>
            <button type="submit" className="danger-solid compact" disabled={busy}>Confirm reject</button>
          </div>
        </form>
      </AnchoredPopover>

      <AnchoredPopover
        anchorRef={noteBtnRef}
        open={mode === 'note'}
        onClose={reset}
        label={`Review note for ${listing.item_name}`}
      >
        <form
          className="popover-form"
          onSubmit={event => {
            event.preventDefault();
            handleDecision(outcome === 'rejected' ? 'rejected' : 'approved');
          }}
        >
          <label htmlFor={`note-${listing.listing_id}`}>Review note</label>
          <input
            id={`note-${listing.listing_id}`}
            type="text"
            placeholder="Optional moderator note"
            value={notes}
            onChange={event => setNotes(event.target.value)}
            disabled={busy}
            autoFocus
          />
          <div className="popover-actions">
            <button type="button" className="quiet compact" disabled={busy} onClick={reset}>Cancel</button>
            <button type="submit" className="primary compact" disabled={busy}>Save note</button>
          </div>
        </form>
      </AnchoredPopover>
    </div>
  );
}
