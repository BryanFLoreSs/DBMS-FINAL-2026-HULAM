// Supabase Edge Function: deliver a HULAM notification as a native push
// through Firebase Cloud Messaging (HTTP v1).
//
// Called by the `trg_dispatch_push_notification` database trigger through
// pg_net, never by the app. Deploy without JWT verification and protect it
// with the shared secret instead:
//   supabase functions deploy send-push --no-verify-jwt
//
// Secrets (supabase secrets set ...):
//   PUSH_WEBHOOK_SECRET        same value as Vault `hulam_push_webhook_secret`
//   FIREBASE_SERVICE_ACCOUNT   the Firebase service-account JSON (one line)
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.

import { createClient, type SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';

const ANDROID_CHANNEL_ID = 'hulam_updates';
const SEND_CONCURRENCY = 20;

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

interface NotificationRow {
  notification_id: number;
  recipient_user_id: number | null;
  audience: 'user' | 'administrators' | 'moderators' | 'all_residents';
  category: string;
  title: string;
  body: string;
  action_type: string | null;
  action_payload: Record<string, unknown> | null;
  created_at: string;
}

interface TokenRow {
  token: string;
}

const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });

function timingSafeEqual(a: string, b: string): boolean {
  const ea = new TextEncoder().encode(a);
  const eb = new TextEncoder().encode(b);
  if (ea.length !== eb.length) return false;
  let diff = 0;
  for (let i = 0; i < ea.length; i++) diff |= ea[i] ^ eb[i];
  return diff === 0;
}

function base64Url(bytes: Uint8Array | string): string {
  const raw = typeof bytes === 'string' ? new TextEncoder().encode(bytes) : bytes;
  let bin = '';
  for (const b of raw) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function pemToPkcs8(pem: string): ArrayBuffer {
  const b64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, '')
    .replace(/-----END PRIVATE KEY-----/, '')
    .replace(/\s+/g, '');
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out.buffer;
}

let cachedAccessToken: { token: string; expiresAt: number } | null = null;

async function getAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedAccessToken && cachedAccessToken.expiresAt - 60 > now) {
    return cachedAccessToken.token;
  }

  const header = base64Url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = base64Url(
    JSON.stringify({
      iss: sa.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3600,
    }),
  );
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToPkcs8(sa.private_key),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = new Uint8Array(
    await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${header}.${claims}`)),
  );
  const assertion = `${header}.${claims}.${base64Url(signature)}`;

  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  if (!res.ok) {
    throw new Error(`Google OAuth failed (${res.status})`);
  }
  const data = (await res.json()) as { access_token: string; expires_in: number };
  cachedAccessToken = { token: data.access_token, expiresAt: now + data.expires_in };
  return data.access_token;
}

async function loadTokens(admin: SupabaseClient, n: NotificationRow): Promise<string[]> {
  let query = admin
    .from('push_device_tokens')
    .select('token, user_accounts!inner(account_role, account_status)')
    .eq('user_accounts.account_status', 'active');

  switch (n.audience) {
    case 'user':
      if (n.recipient_user_id == null) return [];
      query = query.eq('user_id', n.recipient_user_id);
      break;
    case 'administrators':
      query = query.eq('user_accounts.account_role', 'administrator');
      break;
    case 'moderators':
      query = query.in('user_accounts.account_role', ['administrator', 'web_admin']);
      break;
    case 'all_residents':
      query = query.eq('user_accounts.account_role', 'resident');
      break;
    default:
      return [];
  }

  const tokens: string[] = [];
  const pageSize = 1000;
  for (let from = 0; ; from += pageSize) {
    const { data, error } = await query.range(from, from + pageSize - 1);
    if (error) throw new Error(`Token lookup failed: ${error.message}`);
    const rows = (data ?? []) as unknown as TokenRow[];
    tokens.push(...rows.map((r) => r.token));
    if (rows.length < pageSize) break;
  }
  return tokens;
}

function buildData(n: NotificationRow): Record<string, string> {
  // FCM data values must all be strings.
  return {
    notification_id: String(n.notification_id),
    audience: n.audience,
    category: n.category,
    title: n.title,
    body: n.body,
    action_type: n.action_type ?? '',
    action_payload: JSON.stringify(n.action_payload ?? {}),
    created_at: n.created_at,
  };
}

/** Returns true when FCM says the token is dead and should be removed. */
async function sendOne(
  sa: ServiceAccount,
  accessToken: string,
  token: string,
  n: NotificationRow,
): Promise<boolean> {
  const res = await fetch(
    `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        message: {
          token,
          notification: { title: n.title, body: n.body },
          data: buildData(n),
          android: {
            priority: 'HIGH',
            notification: { channel_id: ANDROID_CHANNEL_ID, tag: `hulam-${n.notification_id}` },
          },
          apns: {
            headers: { 'apns-priority': '10' },
            payload: { aps: { sound: 'default' } },
          },
        },
      }),
    },
  );
  if (res.ok) return false;

  const text = await res.text();
  if (res.status === 404 || text.includes('UNREGISTERED')) return true;
  console.warn(`FCM send failed (${res.status}) for notification ${n.notification_id}`);
  return false;
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return json(405, { error: 'Method not allowed' });

  const webhookSecret = Deno.env.get('PUSH_WEBHOOK_SECRET') ?? '';
  const provided = req.headers.get('x-hulam-push-secret') ?? '';
  if (!webhookSecret || !timingSafeEqual(provided, webhookSecret)) {
    return json(401, { error: 'Unauthorized' });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const rawServiceAccount = Deno.env.get('FIREBASE_SERVICE_ACCOUNT');
  if (!supabaseUrl || !serviceKey || !rawServiceAccount) {
    return json(500, { error: 'Push is not configured' });
  }

  let sa: ServiceAccount;
  try {
    sa = JSON.parse(rawServiceAccount) as ServiceAccount;
  } catch {
    return json(500, { error: 'FIREBASE_SERVICE_ACCOUNT is not valid JSON' });
  }

  let notificationId: number;
  try {
    const body = (await req.json()) as { notification_id?: unknown };
    notificationId = Number(body.notification_id);
    if (!Number.isSafeInteger(notificationId) || notificationId <= 0) throw new Error();
  } catch {
    return json(400, { error: 'notification_id is required' });
  }

  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: row, error } = await admin
    .from('notifications')
    .select(
      'notification_id, recipient_user_id, audience, category, title, body, action_type, action_payload, created_at',
    )
    .eq('notification_id', notificationId)
    .maybeSingle();
  if (error) return json(500, { error: 'Notification lookup failed' });
  if (!row) return json(404, { error: 'Notification not found' });

  const notification = row as NotificationRow;

  try {
    const tokens = await loadTokens(admin, notification);
    if (tokens.length === 0) return json(200, { sent: 0 });

    const accessToken = await getAccessToken(sa);
    const dead: string[] = [];
    for (let i = 0; i < tokens.length; i += SEND_CONCURRENCY) {
      const batch = tokens.slice(i, i + SEND_CONCURRENCY);
      const results = await Promise.all(
        batch.map((t) => sendOne(sa, accessToken, t, notification).catch(() => false)),
      );
      results.forEach((isDead, idx) => {
        if (isDead) dead.push(batch[idx]);
      });
    }

    if (dead.length > 0) {
      await admin.from('push_device_tokens').delete().in('token', dead);
    }

    return json(200, { sent: tokens.length - dead.length, removed: dead.length });
  } catch (e) {
    console.error(`Push delivery failed for notification ${notificationId}: ${(e as Error).message}`);
    return json(502, { error: 'Push delivery failed' });
  }
});
