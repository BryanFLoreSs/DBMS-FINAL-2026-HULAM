export const NOTIFICATION_CATEGORY_META = {
  listing_review: { label: 'Listing Review', tone: 'info' },
  booking_request: { label: 'Booking Update', tone: 'info' },
  schedule: { label: 'Schedule', tone: 'attention' },
  message: { label: 'Message', tone: 'info' },
  promotion: { label: 'Promotion', tone: 'good' },
  id_verification: { label: 'ID Verification', tone: 'info' },
  overdue_alert: { label: 'Overdue', tone: 'overdue' },
  payment: { label: 'Payment', tone: 'good' },
  announcement: { label: 'Announcement', tone: 'info' },
  system: { label: 'System', tone: 'muted' },
};

export const NOTIFICATION_TEMPLATES = [
  {
    id: 'promotion',
    label: 'Community Promo',
    audience: 'all_residents',
    category: 'promotion',
    title: 'Barangay 10 Weekend Tool-Sharing Promo',
    body: 'Earn bonus EXP and Trust Points on every completed on-time return this week! Reach Level 2 (Active Sharer) to unlock paid equipment rentals and community fee discounts.',
  },
  {
    id: 'overdue',
    label: 'Overdue Reminder',
    audience: 'overdue_borrowers',
    category: 'overdue_alert',
    title: 'Action needed: Overdue equipment return',
    body: 'Your borrowed or rented item in HULAM is past its return due date. Please coordinate with the equipment owner right away to return the item and complete the handover.',
  },
  {
    id: 'announcement',
    label: 'Barangay 10 Update',
    audience: 'all_residents',
    category: 'announcement',
    title: 'Barangay 10 HULAM Community Update',
    body: 'Thank you for being part of HULAM Barangay 10. Remember to keep your equipment availability calendar up to date and confirm handovers promptly in the app.',
  },
  {
    id: 'maintenance',
    label: 'Maintenance Notice',
    audience: 'all_residents',
    category: 'system',
    title: 'Scheduled HULAM system maintenance',
    body: 'We will perform a brief system update to keep HULAM fast and reliable. Active bookings and deposits remain safe; please expect a short pause in app access during the maintenance window.',
  },
  {
    id: 'mod_brief',
    label: 'Moderator Ops Sync',
    audience: 'moderators',
    category: 'system',
    title: 'Pending moderation queues need review',
    body: 'New equipment listings and Barangay ID verifications are waiting in the Moderator Workspace. Please review pending items when available.',
  },
];

export async function fetchMyNotifications(client, limitCount = 30) {
  const { data, error } = await client.rpc('get_my_notifications', {
    limit_count: limitCount,
  });
  if (error) throw error;
  return data || [];
}

export async function markNotificationRead(client, notificationId = null) {
  const { error } = await client.rpc('mark_notification_read', {
    target_notification_id: notificationId,
  });
  if (error) throw error;
}

export async function sendNotificationEmail(client, payload) {
  const { data, error } = await client.functions.invoke('send-notification-email', {
    body: payload,
  });
  if (error) throw error;
  if (data?.error) throw new Error(data.error);
  return data;
}
