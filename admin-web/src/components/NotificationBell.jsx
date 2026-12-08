import React, { useCallback, useEffect, useRef, useState } from 'react';
import { fetchMyNotifications, markNotificationRead, NOTIFICATION_CATEGORY_META } from '../lib/notifications.js';
import { manila } from '../lib/formatters.js';
import { AnchoredPopover, Badge } from './SharedUi.jsx';

export function NotificationBell({ client, refreshKey, onNavigate }) {
  const [open, setOpen] = useState(false);
  const [items, setItems] = useState([]);
  const [loading, setLoading] = useState(false);
  const btnRef = useRef(null);

  const load = useCallback(async () => {
    if (!client) return;
    setLoading(true);
    try {
      const rows = await fetchMyNotifications(client, 25);
      setItems(rows);
    } catch {
      // Keep UI calm if notifications migration hasn't been applied yet.
    } finally {
      setLoading(false);
    }
  }, [client]);

  useEffect(() => {
    load();
  }, [load, refreshKey]);

  const unreadCount = items.filter(item => !item.is_read).length;

  const handleClose = useCallback(() => {
    setOpen(false);
  }, []);

  async function handleMarkAll() {
    try {
      await markNotificationRead(client, null);
      setItems(current => current.map(item => ({ ...item, is_read: true })));
    } catch {
      // Ignore transient errors.
    }
  }

  async function handleSelect(item) {
    if (!item.is_read) {
      setItems(current =>
        current.map(row =>
          row.notification_id === item.notification_id ? { ...row, is_read: true } : row,
        ),
      );
      void markNotificationRead(client, item.notification_id).catch(() => {});
    }
    if (item.action_path && onNavigate) {
      setOpen(false);
      onNavigate(item.action_path);
    }
  }

  return (
    <div className="notif-bell-wrap">
      <button
        ref={btnRef}
        type="button"
        className="icon-btn quiet"
        aria-label={unreadCount > 0 ? `Notifications (${unreadCount} unread)` : 'Notifications'}
        aria-expanded={open}
        onClick={() => {
          const next = !open;
          setOpen(next);
          if (next) load();
        }}
      >
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9" />
          <path d="M10.3 21a1.94 1.94 0 0 0 3.4 0" />
        </svg>
        {unreadCount > 0 && <span className="notif-dot">{unreadCount > 9 ? '9+' : unreadCount}</span>}
      </button>

      <AnchoredPopover
        anchorRef={btnRef}
        open={open}
        onClose={handleClose}
        label="Notifications"
        maxWidth={360}
      >
        <div className="notif-panel">
          <div className="notif-header">
            <strong>Notifications</strong>
            {unreadCount > 0 && (
              <button type="button" className="link compact" onClick={handleMarkAll}>
                Mark all read
              </button>
            )}
          </div>
          {loading && items.length === 0 ? (
            <p className="muted notif-empty">Loading notifications…</p>
          ) : items.length === 0 ? (
            <p className="muted notif-empty">No notifications yet.</p>
          ) : (
            <ul className="notif-list">
              {items.map(item => (
                <li key={item.notification_id} className={item.is_read ? 'notif-item' : 'notif-item unread'}>
                  <button type="button" className="notif-item-btn" onClick={() => handleSelect(item)}>
                    <div className="notif-item-top">
                      <Badge value={NOTIFICATION_CATEGORY_META[item.category]?.tone || 'info'}>
                        {NOTIFICATION_CATEGORY_META[item.category]?.label || item.category.replace('_', ' ')}
                      </Badge>
                      <span className="muted notif-time">{manila(item.created_at)}</span>
                    </div>
                    <strong className="notif-title">{item.title}</strong>
                    <p className="muted notif-body">{item.body}</p>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      </AnchoredPopover>
    </div>
  );
}
