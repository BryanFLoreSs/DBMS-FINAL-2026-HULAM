// Branded HULAM email helpers shared by edge functions.
// Same template as send-notification-email.

export const RESEND_API_URL = 'https://api.resend.com/emails';

export function escapeHtml(value: string): string {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

const RESERVED_TEST_DOMAINS = ['example.com', 'example.org', 'example.net'];
const RESERVED_TEST_TLDS = ['.test', '.example', '.invalid', '.localhost'];

export function isReservedTestAddress(email: string): boolean {
  const domain = email.trim().toLowerCase().split('@').pop() || '';
  if (!domain) return true;
  if (RESERVED_TEST_DOMAINS.some((d) => domain === d || domain.endsWith(`.${d}`))) return true;
  return RESERVED_TEST_TLDS.some((tld) => domain.endsWith(tld));
}

export function buildBrandedHtml(
  title: string,
  body: string,
  recipientName: string,
  category: string,
): string {
  const safeName = escapeHtml(recipientName || 'Barangay 10 Resident');
  const safeTitle = escapeHtml(title);
  const safeBody = escapeHtml(body).replaceAll('\n', '<br />');
  const tagMap: Record<string, string> = {
    id_verification: 'Barangay ID Verification',
    listing_review: 'Listing Moderation',
    booking_request: 'Booking Update',
    schedule: 'Schedule Arrangement',
    message: 'New Message',
    promotion: 'Promotion & Perks',
    overdue_alert: 'Return Reminder',
    payment: 'Payment Update',
    announcement: 'Barangay 10 Announcement',
    system: 'System Update',
  };
  const tag = escapeHtml(tagMap[category] || 'HULAM Update');

  return `
    <div style="font-family: Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; max-width: 520px; margin: 0 auto; padding: 24px; background: #f4f6f4; color: #121c17;">
      <div style="background: #ffffff; border: 1px solid #dce3de; border-radius: 16px; overflow: hidden;">
        <div style="background: #193e31; color: #ffffff; padding: 18px 24px;">
          <div style="font-size: 12px; text-transform: uppercase; letter-spacing: 0.08em; color: #b7d9c6; font-weight: 700;">${tag}</div>
          <div style="font-size: 20px; font-weight: 700; margin-top: 4px;">HULAM · Barangay 10</div>
        </div>
        <div style="padding: 24px;">
          <p style="margin: 0 0 12px; font-size: 15px; color: #4b5a52;">Hi ${safeName},</p>
          <h2 style="margin: 0 0 12px; font-size: 18px; color: #121c17; line-height: 1.35;">${safeTitle}</h2>
          <p style="margin: 0 0 20px; font-size: 14.5px; line-height: 1.6; color: #24332b;">${safeBody}</p>
          <p style="margin: 0 0 20px; font-size: 14px; line-height: 1.6; color: #24332b;">Open the HULAM app to respond.</p>
          <hr style="border: none; border-top: 1px solid #dce3de; margin: 20px 0;" />
          <p style="margin: 0; font-size: 12.5px; color: #64756c; line-height: 1.5;">
            This message was sent from HULAM (Barangay 10, Malaybalay City Tool &amp; Equipment Sharing System).
          </p>
        </div>
      </div>
    </div>
  `.trim();
}

export async function sendResendEmail(
  apiKey: string,
  fromEmail: string,
  to: string,
  subject: string,
  html: string,
): Promise<{ ok: boolean; status?: number; error?: string }> {
  try {
    const res = await fetch(RESEND_API_URL, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ from: fromEmail, to: [to], subject, html }),
    });
    if (!res.ok) {
      const text = await res.text();
      return { ok: false, status: res.status, error: `Resend ${res.status}: ${text.slice(0, 240)}` };
    }
    return { ok: true };
  } catch (err) {
    return { ok: false, error: String(err).slice(0, 240) };
  }
}
