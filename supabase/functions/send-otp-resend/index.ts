// Supabase Auth "Send Email" Hook (Resend OTP delivery).
// Configure in Supabase Dashboard -> Authentication -> Hooks -> Send Email Hook,
// and set secrets:
//   supabase secrets set SEND_EMAIL_HOOK_SECRET="v1,whsec_..." RESEND_API_KEY=re_... RESEND_FROM_EMAIL="HULAM <noreply@yourdomain.com>"

const RESEND_API_URL = 'https://api.resend.com/emails';
const RESEND_COOLDOWN_MS = 60_000;
const WEBHOOK_TOLERANCE_SECONDS = 300;
const recentEmailSends = new Map<string, number>();

function timingSafeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

function base64ToBytes(b64: string): Uint8Array {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

// Verifies Supabase Auth Send Email Hook signatures (Standard Webhooks v1).
async function verifyAuthHookSignature(
  rawBody: string,
  headers: Headers,
  rawSecret: string,
): Promise<boolean> {
  const msgId = headers.get('webhook-id') || '';
  const msgTimestamp = headers.get('webhook-timestamp') || '';
  const msgSignature = headers.get('webhook-signature') || '';
  if (!msgId || !msgTimestamp || !msgSignature) return false;

  const tsSeconds = Number(msgTimestamp);
  if (!Number.isFinite(tsSeconds)) return false;
  const nowSeconds = Math.floor(Date.now() / 1000);
  if (Math.abs(nowSeconds - tsSeconds) > WEBHOOK_TOLERANCE_SECONDS) return false;

  const secretBase64 = rawSecret.replace(/^v1,/, '').replace(/^whsec_/, '').trim();
  if (!secretBase64) return false;

  let keyBytes: Uint8Array;
  try {
    keyBytes = base64ToBytes(secretBase64);
  } catch {
    return false;
  }

  const key = await crypto.subtle.importKey(
    'raw',
    keyBytes,
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signedPayload = new TextEncoder().encode(`${msgId}.${msgTimestamp}.${rawBody}`);
  const expectedMac = new Uint8Array(await crypto.subtle.sign('HMAC', key, signedPayload));

  for (const part of msgSignature.split(/\s+/)) {
    const [version, sigB64] = part.split(',', 2);
    if (version !== 'v1' || !sigB64) continue;
    try {
      const providedMac = base64ToBytes(sigB64);
      if (timingSafeEqual(expectedMac, providedMac)) return true;
    } catch {
      continue;
    }
  }
  return false;
}

function pruneRecentSends(now: number) {
  for (const [key, sentAt] of recentEmailSends) {
    if (now - sentAt >= RESEND_COOLDOWN_MS) {
      recentEmailSends.delete(key);
    }
  }
}

interface AuthEmailHookPayload {
  user?: {
    email?: string;
    user_metadata?: { full_name?: string };
  };
  email_data?: {
    token?: string;
    token_hash?: string;
    email_action_type?: string;
    redirect_to?: string;
  };
}

function escapeHtml(value: string): string {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function buildEmailContent(payload: AuthEmailHookPayload) {
  const name = escapeHtml(payload.user?.user_metadata?.full_name || 'Barangay 10 Resident');
  const otp = escapeHtml(payload.email_data?.token || '');
  const action = payload.email_data?.email_action_type || 'magiclink';

  const subjectMap: Record<string, string> = {
    signup: 'Verify your HULAM Barangay 10 account',
    magiclink: 'Your HULAM sign-in OTP code',
    recovery: 'Reset your HULAM password',
    email_change: 'Confirm your new HULAM email address',
  };
  const subject = subjectMap[action] || 'Your HULAM verification code';

  const html = `
    <div style="font-family: Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; max-width: 480px; margin: 0 auto; padding: 24px; background: #f5f7f4; color: #18231d;">
      <div style="background: #ffffff; border: 1px solid #d9e0db; border-radius: 16px; padding: 24px;">
        <div style="font-size: 18px; font-weight: 700; color: #193e31; margin-bottom: 8px;">HULAM · Barangay 10</div>
        <p style="margin: 0 0 16px; line-height: 1.5;">Hi ${name},</p>
        <p style="margin: 0 0 16px; line-height: 1.5;">Use the one-time verification code below to continue in HULAM:</p>
        <div style="font-size: 32px; font-weight: 800; letter-spacing: 6px; text-align: center; padding: 16px; background: #eff2ee; border-radius: 12px; color: #193e31; margin-bottom: 16px;">
          ${otp}
        </div>
        <p style="margin: 0; font-size: 13px; color: #4e5a52; line-height: 1.5;">
          If you did not request this code, you can safely ignore this email. Never share your OTP code with anyone.
        </p>
      </div>
    </div>
  `.trim();

  return { subject, html };
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') {
    return new Response(JSON.stringify({ error: 'Method not allowed' }), {
      status: 405,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  const hookSecret = Deno.env.get('SEND_EMAIL_HOOK_SECRET');
  const apiKey = Deno.env.get('RESEND_API_KEY');
  const fromEmail = Deno.env.get('RESEND_FROM_EMAIL') || 'HULAM <onboarding@resend.dev>';
  if (!hookSecret) {
    return new Response(JSON.stringify({ error: 'SEND_EMAIL_HOOK_SECRET is not configured' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }
  if (!apiKey) {
    return new Response(JSON.stringify({ error: 'RESEND_API_KEY is not configured' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  const rawBody = await req.text();
  const signatureValid = await verifyAuthHookSignature(rawBody, req.headers, hookSecret);
  if (!signatureValid) {
    return new Response(JSON.stringify({ error: 'Invalid webhook signature' }), {
      status: 401,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  let payload: AuthEmailHookPayload;
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return new Response(JSON.stringify({ error: 'Invalid JSON payload' }), {
      status: 400,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  const recipient = payload.user?.email?.trim();
  const otp = payload.email_data?.token;
  if (!recipient || !otp) {
    return new Response(JSON.stringify({ error: 'Missing recipient email or OTP token' }), {
      status: 400,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  const recipientKey = recipient.toLowerCase();
  const now = Date.now();
  pruneRecentSends(now);
  const lastSentAt = recentEmailSends.get(recipientKey);
  if (lastSentAt !== undefined && now - lastSentAt < RESEND_COOLDOWN_MS) {
    const retryAfterSeconds = Math.max(
      1,
      Math.ceil((RESEND_COOLDOWN_MS - (now - lastSentAt)) / 1000),
    );
    return new Response(
      JSON.stringify({
        error: 'Please wait 1 minute before requesting another code.',
        retry_after_seconds: retryAfterSeconds,
      }),
      {
        status: 429,
        headers: {
          'Content-Type': 'application/json',
          'Retry-After': String(retryAfterSeconds),
        },
      },
    );
  }

  const { subject, html } = buildEmailContent(payload);
  const resendResponse = await fetch(RESEND_API_URL, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${apiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      from: fromEmail,
      to: [recipient],
      subject,
      html,
    }),
  });

  if (!resendResponse.ok) {
    const body = await resendResponse.text();
    return new Response(JSON.stringify({ error: 'Resend delivery failed', detail: body }), {
      status: 502,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  recentEmailSends.set(recipientKey, now);
  return new Response(JSON.stringify({}), {
    status: 200,
    headers: { 'Content-Type': 'application/json' },
  });
});
