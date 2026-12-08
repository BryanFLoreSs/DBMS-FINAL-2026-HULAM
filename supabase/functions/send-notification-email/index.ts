// Supabase Edge Function: In-app notifications + Resend emailer for HULAM.
// Uses existing secrets:
//   RESEND_API_KEY, RESEND_FROM_EMAIL, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const RESEND_API_URL = 'https://api.resend.com/emails';
// Stay under Resend's per-second rate limit during broadcasts.
const SEND_SPACING_MS = 300;
const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Content-Type': 'application/json',
};

interface NotifyRequest {
  audience?: 'user' | 'administrators' | 'moderators' | 'all_residents' | 'overdue_borrowers';
  recipient_user_id?: number;
  category?:
    | 'id_verification'
    | 'listing_review'
    | 'booking_request'
    | 'schedule'
    | 'message'
    | 'promotion'
    | 'overdue_alert'
    | 'payment'
    | 'announcement'
    | 'system';
  title?: string;
  body?: string;
  action_path?: string | null;
  action_type?: string | null;
  action_payload?: Record<string, unknown> | null;
  send_email?: boolean;
}

const MODERATOR_ALLOWED_CATEGORIES = new Set([
  'id_verification',
  'listing_review',
  'overdue_alert',
]);

const VALID_CATEGORIES = new Set([
  'id_verification',
  'listing_review',
  'booking_request',
  'schedule',
  'message',
  'promotion',
  'overdue_alert',
  'payment',
  'announcement',
  'system',
]);

const VALID_ACTION_TYPES = new Set([
  'auto_arrange_dates',
  'open_schedule',
  'open_chat',
  'open_listing',
  'open_requests',
  'open_inbox',
  'open_profile',
  'open_explore',
  'open_verification',
  'request_new_dates',
  'respond_date_offer',
]);

function defaultActionTypeForCategory(category: string): string | null {
  switch (category) {
    case 'promotion':
    case 'announcement':
      return 'open_explore';
    case 'id_verification':
      return 'open_verification';
    case 'overdue_alert':
      return 'open_requests';
    case 'listing_review':
      return 'open_listing';
    case 'booking_request':
    case 'payment':
      return 'open_requests';
    case 'schedule':
      return 'open_schedule';
    case 'message':
      return 'open_chat';
    default:
      return null;
  }
}

function escapeHtml(value: string): string {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

const RESERVED_TEST_DOMAINS = ['example.com', 'example.org', 'example.net'];
const RESERVED_TEST_TLDS = ['.test', '.example', '.invalid', '.localhost'];

function isReservedTestAddress(email: string): boolean {
  const domain = email.trim().toLowerCase().split('@').pop() || '';
  if (!domain) return true;
  if (RESERVED_TEST_DOMAINS.some(d => domain === d || domain.endsWith(`.${d}`))) return true;
  return RESERVED_TEST_TLDS.some(tld => domain.endsWith(tld));
}

function buildBrandedHtml(title: string, body: string, recipientName: string, category: string) {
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
          <hr style="border: none; border-top: 1px solid #dce3de; margin: 20px 0;" />
          <p style="margin: 0; font-size: 12.5px; color: #64756c; line-height: 1.5;">
            This message was sent from HULAM (Barangay 10, Malaybalay City Tool &amp; Equipment Sharing System).
          </p>
        </div>
      </div>
    </div>
  `.trim();
}

async function sendResendEmail(
  apiKey: string,
  fromEmail: string,
  to: string,
  subject: string,
  html: string,
): Promise<{ ok: boolean; error?: string }> {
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
      return { ok: false, error: `Resend ${res.status}: ${text.slice(0, 240)}` };
    }
    return { ok: true };
  } catch (err) {
    return { ok: false, error: String(err).slice(0, 240) };
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS_HEADERS });
  }
  if (req.method !== 'POST') {
    return new Response(JSON.stringify({ error: 'Method not allowed' }), {
      status: 405,
      headers: CORS_HEADERS,
    });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const resendKey = Deno.env.get('RESEND_API_KEY') || '';
  const fromEmail = Deno.env.get('RESEND_FROM_EMAIL') || 'HULAM <onboarding@resend.dev>';

  if (!supabaseUrl || !serviceKey) {
    return new Response(JSON.stringify({ error: 'Server environment not configured' }), {
      status: 500,
      headers: CORS_HEADERS,
    });
  }

  const authHeader = req.headers.get('Authorization') || '';
  const token = authHeader.replace(/^Bearer\s+/i, '').trim();
  if (!token) {
    return new Response(JSON.stringify({ error: 'Authentication required' }), {
      status: 401,
      headers: CORS_HEADERS,
    });
  }

  const adminClient = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: userRes, error: authErr } = await adminClient.auth.getUser(token);
  if (authErr || !userRes?.user) {
    return new Response(JSON.stringify({ error: 'Invalid session' }), {
      status: 401,
      headers: CORS_HEADERS,
    });
  }

  const { data: caller } = await adminClient
    .from('user_accounts')
    .select('user_id, full_name, account_role, account_status')
    .eq('auth_user_id', userRes.user.id)
    .eq('account_status', 'active')
    .maybeSingle();

  if (!caller || !['administrator', 'web_admin'].includes(caller.account_role)) {
    return new Response(JSON.stringify({ error: 'Moderator or administrator access required' }), {
      status: 403,
      headers: CORS_HEADERS,
    });
  }

  let payload: NotifyRequest;
  try {
    payload = await req.json();
  } catch {
    return new Response(JSON.stringify({ error: 'Invalid JSON payload' }), {
      status: 400,
      headers: CORS_HEADERS,
    });
  }

  const audience = payload.audience || 'user';
  const category = payload.category || 'announcement';
  const title = String(payload.title || '').trim().slice(0, 140);
  const body = String(payload.body || '').trim().slice(0, 2000);
  const actionPath = payload.action_path ? String(payload.action_path).trim().slice(0, 160) : null;
  const requestedActionType = payload.action_type ? String(payload.action_type).trim() : null;
  const actionType = requestedActionType && VALID_ACTION_TYPES.has(requestedActionType)
    ? requestedActionType
    : defaultActionTypeForCategory(category);
  const actionPayload = payload.action_payload && typeof payload.action_payload === 'object' && !Array.isArray(payload.action_payload)
    ? payload.action_payload
    : {};
  const sendEmail = payload.send_email !== false;

  if (!title || !body || !VALID_CATEGORIES.has(category)) {
    return new Response(JSON.stringify({ error: 'Title, body, and valid category are required' }), {
      status: 400,
      headers: CORS_HEADERS,
    });
  }

  if (caller.account_role === 'web_admin') {
    if (audience !== 'user' || !MODERATOR_ALLOWED_CATEGORIES.has(category)) {
      return new Response(
        JSON.stringify({ error: 'System administrator access required for broadcasts' }),
        { status: 403, headers: CORS_HEADERS },
      );
    }
  }

  // Resolve target recipients
  let recipients: Array<{ user_id: number; full_name: string; email: string | null }> = [];
  let storedAudience: 'user' | 'administrators' | 'moderators' | 'all_residents' = 'user';

  if (audience === 'user') {
    if (!payload.recipient_user_id) {
      return new Response(JSON.stringify({ error: 'recipient_user_id is required' }), {
        status: 400,
        headers: CORS_HEADERS,
      });
    }
    const { data: rec } = await adminClient
      .from('user_accounts')
      .select('user_id, full_name, email')
      .eq('user_id', payload.recipient_user_id)
      .maybeSingle();
    if (!rec) {
      return new Response(JSON.stringify({ error: 'Recipient not found' }), {
        status: 404,
        headers: CORS_HEADERS,
      });
    }
    recipients = [rec];
    storedAudience = 'user';
  } else if (audience === 'overdue_borrowers') {
    const { data: overdueRows } = await adminClient
      .from('equipment_transactions')
      .select('equipment_requests!inner(requester:user_accounts!requester_id(user_id, full_name, email))')
      .eq('transaction_status', 'released')
      .lt('return_due_at', new Date().toISOString());

    const unique = new Map<number, { user_id: number; full_name: string; email: string | null }>();
    for (const row of overdueRows || []) {
      const reqObj = Array.isArray(row.equipment_requests)
        ? row.equipment_requests[0]
        : row.equipment_requests;
      const borrower = reqObj && (Array.isArray(reqObj.requester) ? reqObj.requester[0] : reqObj.requester);
      if (borrower?.user_id) unique.set(borrower.user_id, borrower);
    }
    recipients = Array.from(unique.values());
    storedAudience = 'user';
  } else {
    storedAudience = audience;
    const roleFilter =
      audience === 'administrators'
        ? ['administrator']
        : audience === 'moderators'
          ? ['web_admin']
          : ['resident'];
    const { data: rows } = await adminClient
      .from('user_accounts')
      .select('user_id, full_name, email')
      .in('account_role', roleFilter)
      .eq('account_status', 'active')
      .limit(200);
    recipients = rows || [];
  }

  let emailsSent = 0;
  let emailsFailed = 0;
  let emailsSkipped = 0;
  let lastError: string | null = null;

  if (sendEmail && resendKey && recipients.length > 0) {
    let first = true;
    for (const rec of recipients) {
      if (!rec.email) continue;
      if (isReservedTestAddress(rec.email)) {
        emailsSkipped += 1;
        continue;
      }
      if (!first) await sleep(SEND_SPACING_MS);
      first = false;
      const html = buildBrandedHtml(title, body, rec.full_name, category);
      const result = await sendResendEmail(resendKey, fromEmail, rec.email, `[HULAM] ${title}`, html);
      if (result.ok) {
        emailsSent += 1;
      } else {
        emailsFailed += 1;
        lastError = result.error || 'Email delivery failed';
      }
    }
  }

  const emailStatus = !sendEmail
    ? 'not_requested'
    : !resendKey
      ? 'skipped'
      : emailsSent > 0 && emailsFailed === 0
        ? 'sent'
        : emailsFailed > 0
          ? 'failed'
          : 'skipped';

  const emailNote = lastError
    ?? (emailStatus === 'skipped' && emailsSkipped > 0
      ? `Skipped ${emailsSkipped} test address(es) (example.com etc.)`
      : null);

  if (audience === 'overdue_borrowers') {
    if (recipients.length > 0) {
      const { error: insertError } = await adminClient.from('notifications').insert(
        recipients.map(rec => ({
          recipient_user_id: rec.user_id,
          audience: 'user',
          category,
          title,
          body,
          action_path: actionPath,
          action_type: actionType,
          action_payload: actionPayload,
          email_status: emailStatus,
          email_error: emailNote,
          created_by: caller.user_id,
        })),
      );
      if (insertError) {
        console.error('Failed to record overdue notifications:', insertError.message);
        return new Response(JSON.stringify({ error: 'Failed to save notification records' }), {
          status: 500,
          headers: CORS_HEADERS,
        });
      }
    }
  } else {
    const { error: insertError } = await adminClient.from('notifications').insert({
      recipient_user_id: storedAudience === 'user' ? recipients[0]?.user_id : null,
      audience: storedAudience,
      category,
      title,
      body,
      action_path: actionPath,
      action_type: actionType,
      action_payload: actionPayload,
      email_status: emailStatus,
      email_error: emailNote,
      created_by: caller.user_id,
    });
    if (insertError) {
      console.error('Failed to record notification:', insertError.message);
      return new Response(JSON.stringify({ error: 'Failed to save notification record' }), {
        status: 500,
        headers: CORS_HEADERS,
      });
    }
  }

  return new Response(
    JSON.stringify({
      ok: true,
      recipient_count: recipients.length,
      emails_sent: emailsSent,
      emails_failed: emailsFailed,
      emails_skipped: emailsSkipped,
      email_status: emailStatus,
    }),
    { status: 200, headers: CORS_HEADERS },
  );
});
