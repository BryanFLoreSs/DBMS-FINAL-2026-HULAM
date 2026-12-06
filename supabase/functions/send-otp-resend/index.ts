// Supabase Auth "Send Email" Hook (Resend OTP delivery).
// Configure in Supabase Dashboard -> Authentication -> Hooks -> Send Email Hook,
// and set secrets:
//   supabase secrets set RESEND_API_KEY=re_... RESEND_FROM_EMAIL="HULAM <noreply@yourdomain.com>"

const RESEND_API_URL = 'https://api.resend.com/emails';
const RESEND_COOLDOWN_MS = 60_000;
const recentEmailSends = new Map<string, number>();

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

  const apiKey = Deno.env.get('RESEND_API_KEY');
  const fromEmail = Deno.env.get('RESEND_FROM_EMAIL') || 'HULAM <onboarding@resend.dev>';
  if (!apiKey) {
    return new Response(JSON.stringify({ error: 'RESEND_API_KEY is not configured' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  let payload: AuthEmailHookPayload;
  try {
    payload = await req.json();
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
