// Supabase Edge Function: sends notification emails queued by the database
// (notifications.email_status = 'queued'). Called every 2 minutes by the
// hulam-deliver-queued-emails pg_cron job, never by app clients.
//
// Deploy with --no-verify-jwt. Callers must send the x-hulam-cron-secret
// header matching the CRON_SECRET function secret.
// Secrets: CRON_SECRET, RESEND_API_KEY, RESEND_FROM_EMAIL,
//          SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import {
  buildBrandedHtml,
  isReservedTestAddress,
  sendResendEmail,
} from '../_shared/email_template.ts';

const JSON_HEADERS = { 'Content-Type': 'application/json' };
const BATCH_SIZE = 50;
// Stay under Resend's per-second rate limit.
const SEND_SPACING_MS = 300;

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

// Rate limits and server errors are worth another try on the next run.
function isRetryable(status?: number): boolean {
  return status === undefined || status === 429 || status >= 500;
}

interface ClaimedEmail {
  notification_id: number;
  title: string;
  body: string;
  category: string;
  full_name: string | null;
  email: string | null;
}

function constantTimeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const x = enc.encode(a);
  const y = enc.encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  }
  return diff === 0;
}

function json(status: number, payload: unknown): Response {
  return new Response(JSON.stringify(payload), { status, headers: JSON_HEADERS });
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') {
    return json(405, { error: 'Method not allowed' });
  }

  const expected = Deno.env.get('CRON_SECRET') || '';
  const provided = req.headers.get('x-hulam-cron-secret') || '';
  if (!expected || !constantTimeEqual(provided, expected)) {
    return json(401, { error: 'Unauthorized' });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const resendKey = Deno.env.get('RESEND_API_KEY') || '';
  const fromEmail = Deno.env.get('RESEND_FROM_EMAIL') || 'HULAM <onboarding@resend.dev>';
  if (!supabaseUrl || !serviceKey) {
    return json(500, { error: 'Server is missing Supabase configuration' });
  }
  if (!resendKey) {
    // Leave emails queued until email sending is configured.
    return json(503, { error: 'RESEND_API_KEY is not configured' });
  }

  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data, error } = await admin.rpc('claim_queued_emails', { p_limit: BATCH_SIZE });
  if (error) {
    return json(500, { error: `Could not claim queued emails: ${error.message}` });
  }

  let sent = 0;
  let failed = 0;
  let skipped = 0;
  let retried = 0;
  let first = true;

  for (const row of (data ?? []) as ClaimedEmail[]) {
    let status: 'sent' | 'failed' | 'skipped';
    let emailError: string | null = null;

    if (!row.email || isReservedTestAddress(row.email)) {
      status = 'skipped';
      emailError = row.email ? 'Reserved test address' : 'Recipient has no email address';
    } else {
      if (!first) await sleep(SEND_SPACING_MS);
      first = false;
      const html = buildBrandedHtml(row.title, row.body, row.full_name ?? '', row.category);
      const result = await sendResendEmail(resendKey, fromEmail, row.email, `[HULAM] ${row.title}`, html);
      if (!result.ok && isRetryable(result.status)) {
        const { error: retryError } = await admin.rpc('release_email_for_retry', {
          p_notification_id: row.notification_id,
          p_error: (result.error ?? 'Unknown error').slice(0, 500),
        });
        if (retryError) {
          console.error('Could not requeue email', row.notification_id, retryError.message);
        }
        retried += 1;
        continue;
      }
      status = result.ok ? 'sent' : 'failed';
      emailError = result.ok ? null : (result.error ?? 'Unknown error').slice(0, 500);
    }

    const { error: updateError } = await admin
      .from('notifications')
      .update({ email_status: status, email_error: emailError })
      .eq('notification_id', row.notification_id);
    if (updateError) {
      console.error('Could not record email status', row.notification_id, updateError.message);
    }

    if (status === 'sent') sent += 1;
    else if (status === 'failed') failed += 1;
    else skipped += 1;
  }

  return json(200, { sent, failed, skipped, retried });
});
