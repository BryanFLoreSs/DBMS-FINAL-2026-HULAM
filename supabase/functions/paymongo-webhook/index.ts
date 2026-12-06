// Handles PayMongo webhook events (checkout_session.payment.paid) idempotently.
// Secrets required:
//   supabase secrets set PAYMONGO_WEBHOOK_SECRET=whsk_... SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=...

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.49.1';

async function verifyPaymongoSignature(rawBody: string, header: string, secret: string): Promise<boolean> {
  const parts = Object.fromEntries(
    header.split(',').map(part => {
      const [k, ...v] = part.trim().split('=');
      return [k, v.join('=')];
    }),
  );
  const timestamp = parts.t;
  const expected = parts.li || parts.te;
  if (!timestamp || !expected) return false;

  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const mac = await crypto.subtle.sign('HMAC', key, encoder.encode(`${timestamp}.${rawBody}`));
  const computed = Array.from(new Uint8Array(mac))
    .map(b => b.toString(16).padStart(2, '0'))
    .join('');

  if (computed.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < computed.length; i++) {
    diff |= computed.charCodeAt(i) ^ expected.charCodeAt(i);
  }
  return diff === 0;
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') {
    return new Response('Method not allowed', { status: 405 });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const webhookSecret = Deno.env.get('PAYMONGO_WEBHOOK_SECRET');
  if (!supabaseUrl || !serviceKey || !webhookSecret) {
    return new Response('Webhook not configured', { status: 500 });
  }

  const rawBody = await req.text();
  const sigHeader = req.headers.get('Paymongo-Signature') || '';
  const valid = await verifyPaymongoSignature(rawBody, sigHeader, webhookSecret);
  if (!valid) {
    return new Response('Invalid signature', { status: 401 });
  }

  let payload: Record<string, any>;
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return new Response('Invalid JSON body', { status: 400 });
  }
  const eventId = payload?.data?.id as string | undefined;
  const eventType = payload?.data?.attributes?.type as string | undefined;
  const resource = payload?.data?.attributes?.data;
  const checkoutId = resource?.id as string | undefined;
  const metadata = resource?.attributes?.metadata || {};
  const txId = Number(metadata.transaction_id);

  if (!eventId || !eventType) {
    return new Response('Malformed event', { status: 400 });
  }

  const admin = createClient(supabaseUrl, serviceKey);

  // Resolve transaction via metadata or paymongo_checkout_id.
  let resolvedTxId: number | null = Number.isInteger(txId) && txId > 0 ? txId : null;
  if (!resolvedTxId && checkoutId) {
    const { data: found } = await admin
      .from('equipment_transactions')
      .select('transaction_id')
      .eq('paymongo_checkout_id', checkoutId)
      .maybeSingle();
    resolvedTxId = found?.transaction_id ?? null;
  }

  const amountCentavos = Number(resource?.attributes?.payments?.[0]?.attributes?.amount || 0);
  const { error: insertEventError } = await admin.from('payment_events').insert({
    transaction_id: resolvedTxId,
    provider: 'paymongo',
    external_event_id: eventId,
    event_type: eventType,
    amount_centavos: Number.isFinite(amountCentavos) && amountCentavos >= 0 ? amountCentavos : 0,
    status: eventType === 'checkout_session.payment.paid' ? 'paid' : 'received',
  });

  // Duplicate webhook delivery -> idempotent 200 OK.
  if (insertEventError && insertEventError.code === '23505') {
    return new Response(JSON.stringify({ ok: true, duplicate: true }), {
      status: 200,
      headers: { 'Content-Type': 'application/json' },
    });
  }
  if (insertEventError) {
    return new Response('Failed to record payment event', { status: 500 });
  }

  if (eventType === 'checkout_session.payment.paid' && resolvedTxId) {
    const now = new Date().toISOString();
    const { data: existing, error: readError } = await admin
      .from('equipment_transactions')
      .select('deposit_confirmed_at')
      .eq('transaction_id', resolvedTxId)
      .maybeSingle();

    if (readError) {
      return new Response('Failed to load transaction', { status: 500 });
    }

    const { error: updateError } = await admin
      .from('equipment_transactions')
      .update({
        payment_status: 'paid',
        paid_at: now,
        deposit_confirmed_at: existing?.deposit_confirmed_at || now,
      })
      .eq('transaction_id', resolvedTxId);

    if (updateError) {
      return new Response('Failed to update transaction payment status', { status: 500 });
    }
  }

  return new Response(JSON.stringify({ ok: true }), {
    status: 200,
    headers: { 'Content-Type': 'application/json' },
  });
});
