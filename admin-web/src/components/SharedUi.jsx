import React, { useEffect, useLayoutEffect, useRef } from 'react';
import { createPortal } from 'react-dom';

const TONES = {
  good: 'good',
  attention: 'attention',
  danger: 'danger',
  info: 'info',
  muted: 'muted',
  active: 'good',
  approved: 'good',
  returned: 'good',
  administrator: 'good',
  verified: 'good',
  paid: 'good',
  healthy: 'good',
  inactive: 'muted',
  resident: 'muted',
  waived: 'muted',
  pending: 'attention',
  pending_id: 'attention',
  unpaid: 'attention',
  awaiting_release: 'attention',
  degraded: 'attention',
  rejected: 'danger',
  rejected_id: 'danger',
  failed: 'danger',
  overdue: 'danger',
  released: 'info',
  web_admin: 'info',
};

const LABELS = {
  active: 'Active',
  inactive: 'Inactive',
  approved: 'Approved',
  rejected: 'Rejected',
  pending: 'Pending review',
  awaiting_release: 'Awaiting pickup',
  released: 'With borrower',
  returned: 'Returned',
  overdue: 'Overdue',
  resident: 'Resident',
  web_admin: 'Moderator',
  administrator: 'System Admin',
  verified: 'ID Verified',
  pending_id: 'ID Pending',
  rejected_id: 'ID Rejected',
  paid: 'Paid (PayMongo)',
  unpaid: 'Unpaid',
  failed: 'Payment failed',
  waived: 'Free borrow',
  healthy: 'Healthy',
  degraded: 'Attention',
};

export function Badge({ value, children }) {
  return <span className={`badge ${TONES[value] || 'muted'}`}>{children || LABELS[value] || value}</span>;
}

export function BrandMark({ size = 40 }) {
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

export function StatusAlert({ kind, onDismiss, children }) {
  return (
    <div className={kind} role={kind === 'error' ? 'alert' : 'status'}>
      {kind === 'error' ? (
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <circle cx="12" cy="12" r="10" /><path d="M12 8v4" /><path d="M12 16h.01" />
        </svg>
      ) : (
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <circle cx="12" cy="12" r="10" /><path d="m9 12 2 2 4-4" />
        </svg>
      )}
      <span className="toast-text">{children}</span>
      {onDismiss && (
        <button
          type="button"
          className="toast-dismiss"
          aria-label="Dismiss notification"
          onClick={onDismiss}
        >
          ×
        </button>
      )}
    </div>
  );
}

export function AnchoredPopover({
  anchorRef,
  open,
  onClose,
  label,
  maxWidth = 300,
  children,
}) {
  const panelRef = useRef(null);
  const onCloseRef = useRef(onClose);
  onCloseRef.current = onClose;
  const [pos, setPos] = React.useState(null);

  useLayoutEffect(() => {
    if (!open) {
      setPos(null);
      return;
    }

    function updatePosition() {
      const anchor = anchorRef.current;
      if (!anchor) return;
      const rect = anchor.getBoundingClientRect();
      const panelWidth = Math.min(maxWidth, window.innerWidth - 24);
      const estimatedHeight = 200;
      const openAbove =
        window.innerHeight - rect.bottom < estimatedHeight && rect.top > estimatedHeight;
      const left = Math.max(
        12,
        Math.min(rect.right - panelWidth, window.innerWidth - panelWidth - 12),
      );
      const maxHeight = Math.max(
        160,
        openAbove ? rect.top - 20 : window.innerHeight - rect.bottom - 20,
      );
      setPos({
        left,
        width: panelWidth,
        maxHeight,
        top: openAbove ? undefined : rect.bottom + 8,
        bottom: openAbove ? window.innerHeight - rect.top + 8 : undefined,
      });
    }

    updatePosition();

    function handlePointerDown(event) {
      if (
        panelRef.current?.contains(event.target) ||
        anchorRef.current?.contains(event.target)
      ) {
        return;
      }
      onCloseRef.current?.();
    }

    function handleKeyDown(event) {
      if (event.key === 'Escape') {
        event.preventDefault();
        onCloseRef.current?.();
        anchorRef.current?.focus();
      }
    }

    window.addEventListener('resize', updatePosition);
    window.addEventListener('scroll', updatePosition, true);
    document.addEventListener('pointerdown', handlePointerDown);
    document.addEventListener('keydown', handleKeyDown);
    return () => {
      window.removeEventListener('resize', updatePosition);
      window.removeEventListener('scroll', updatePosition, true);
      document.removeEventListener('pointerdown', handlePointerDown);
      document.removeEventListener('keydown', handleKeyDown);
    };
  }, [open, anchorRef, maxWidth]);

  if (!open || !pos) return null;

  return createPortal(
    <div
      ref={panelRef}
      className="action-popover"
      role="dialog"
      aria-label={label}
      style={{
        left: `${pos.left}px`,
        width: `${pos.width}px`,
        maxHeight: `${pos.maxHeight}px`,
        top: pos.top !== undefined ? `${pos.top}px` : undefined,
        bottom: pos.bottom !== undefined ? `${pos.bottom}px` : undefined,
      }}
    >
      {children}
    </div>,
    document.body,
  );
}

export function ConfirmDialog({ dialog, busy, onConfirm, onCancel }) {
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

export function SearchBar({ label, placeholder, value, onChange, resultCount, totalCount }) {
  return (
    <div className="search-row">
      <label className="sr-only" htmlFor="portal-search">{label}</label>
      <div className="search-field">
        <svg className="search-icon" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <circle cx="11" cy="11" r="8" /><path d="m21 21-4.3-4.3" />
        </svg>
        <input
          id="portal-search"
          type="search"
          value={value}
          placeholder={placeholder}
          onChange={event => onChange(event.target.value)}
        />
        {value && (
          <button
            type="button"
            className="quiet compact search-clear"
            aria-label="Clear search"
            onClick={() => onChange('')}
          >
            Clear
          </button>
        )}
      </div>
      {value.trim() && (
        <span className="muted search-meta">
          {resultCount} of {totalCount} matching
        </span>
      )}
    </div>
  );
}

export function PaginationBar({ page, totalPages, hasNext, totalItems, busy, onPageChange }) {
  if (totalItems === 0 || totalPages <= 1) return null;
  return (
    <div className="pager">
      <button type="button" className="quiet compact" disabled={busy || page <= 0} onClick={() => onPageChange(page - 1)}>
        Previous
      </button>
      <span className="muted">Page {page + 1} of {totalPages} · {totalItems} records</span>
      <button type="button" className="quiet compact" disabled={busy || !hasNext} onClick={() => onPageChange(page + 1)}>
        Next
      </button>
    </div>
  );
}
