// Creates a PayMongo Checkout Session for an approved HULAM rental transaction.
// Secrets required:
//   supabase secrets set PAYMONGO_SECRET_KEY=sk_test_... SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=...
// Optional:
//   supabase secrets set PAYMONGO_SUCCESS_URL=https://dbms-final-2026-hulam.vercel.app/?payment=success
//   supabase secrets set PAYMONGO_CANCEL_URL=https://dbms-final-2026-hulam.vercel.app/?payment=cancelled

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.49.1';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

function json(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (req.method !== 'POST') {
    return json(405, { error: 'Method not allowed' });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const paymongoKey = Deno.env.get('PAYMONGO_SECRET_KEY');
  if (!supabaseUrl || !serviceKey || !paymongoKey) {
    return json(500, { error: 'PayMongo payment service is not configured yet.' });
  }

  const authHeader = req.headers.get('Authorization') || '';
  const token = authHeader.replace(/^Bearer\s+/i, '').trim();
  if (!token) {
    return json(401, { error: 'Sign in required' });
  }

  let body: { request_id?: number };
  try {
    body = await req.json();
  } catch {
    return json(400, { error: 'Invalid JSON request body' });
  }

  const requestId = Number(body.request_id);
  if (!Number.isInteger(requestId) || requestId <= 0) {
    return json(400, { error: 'Valid request_id is required' });
  }

  const admin = createClient(supabaseUrl, serviceKey);
  const { data: userData, error: authError } = await admin.auth.getUser(token);
  if (authError || !userData?.user) {
    return json(401, { error: 'Invalid session' });
  }

  const { data: account } = await admin
    .from('user_accounts')
    .select('user_id, full_name, email')
    .eq('auth_user_id', userData.user.id)
    .eq('account_status', 'active')
    .maybeSingle();

  if (!account) {
    return json(403, { error: 'Active resident account required' });
  }

  const { data: claimRows, error: claimError } = await admin.rpc('claim_paymongo_checkout', {
    p_request_id: requestId,
    p_requester_id: account.user_id,
  });

  if (claimError) {
    return json(500, { error: 'Failed to lock booking transaction for checkout' });
  }

  const claim = Array.isArray(claimRows) ? claimRows[0] : claimRows;
  if (!claim || claim.claim_status === 'not_found') {
    return json(404, { error: 'Booking not found' });
  }
  if (claim.claim_status === 'forbidden') {
    return json(403, { error: 'Only the borrower can pay for this booking' });
  }
  if (claim.claim_status === 'not_approved') {
    return json(400, { error: 'Only approved bookings require PayMongo GCash deposit payment' });
  }
  if (claim.claim_status === 'tx_not_found') {
    return json(404, { error: 'Transaction record not found' });
  }
  if (claim.claim_status === 'already_paid') {
    return json(409, { error: 'This booking deposit is already paid' });
  }
  if (claim.claim_status === 'in_progress') {
    return json(409, { error: 'Payment checkout is already being created. Please wait a moment and try again.' });
  }

  const isRental = claim.request_type === 'rent';
  const rentalFee = isRental ? Number(claim.agreed_rental_fee || 0) : 0;
  const depositAmount = Number(claim.deposit_amount ?? 100);
  const serviceFee = isRental ? Number(claim.service_fee || 0) : 0;

  if (claim.claim_status === 'reuse_existing' && claim.paymongo_checkout_id && claim.paymongo_checkout_url) {
    return json(200, {
      checkout_id: claim.paymongo_checkout_id,
      checkout_url: claim.paymongo_checkout_url,
      deposit_amount: depositAmount,
      agreed_rental_fee: rentalFee,
      service_fee: serviceFee,
      total_amount: Number((depositAmount + rentalFee + serviceFee).toFixed(2)),
    });
  }

  const txId = Number(claim.transaction_id);
  const rentalCentavos = Math.round(rentalFee * 100);
  const depositCentavos = Math.round(depositAmount * 100);
  const serviceCentavos = Math.round(serviceFee * 100);
  const totalCentavos = rentalCentavos + depositCentavos + serviceCentavos;
  if (totalCentavos <= 0) {
    await admin.rpc('release_paymongo_checkout_claim', { p_transaction_id: txId });
    return json(400, { error: 'Payable deposit amount must be greater than zero' });
  }

  const itemName = (claim.item_name as string | null) || 'Equipment Booking';
  const successUrl = Deno.env.get('PAYMONGO_SUCCESS_URL') || 'io.supabase.hulam://payment-success/';
  const cancelUrl = Deno.env.get('PAYMONGO_CANCEL_URL') || 'io.supabase.hulam://payment-cancel/';

  const lineItems = [
    ...(depositCentavos > 0
      ? [
          {
            currency: 'PHP',
            amount: depositCentavos,
            name: `${itemName} — Refundable Deposit (#${requestId})`,
            quantity: 1,
          },
        ]
      : []),
    ...(rentalCentavos > 0
      ? [
          {
            currency: 'PHP',
            amount: rentalCentavos,
            name: `${itemName} — Rental Fee (#${requestId})`,
            quantity: 1,
          },
        ]
      : []),
    ...(serviceCentavos > 0
      ? [
          {
            currency: 'PHP',
            amount: serviceCentavos,
            name: 'HULAM Platform Service Fee (Admin Maintainer)',
            quantity: 1,
          },
        ]
      : []),
  ];

  const checkoutDescription = isRental
    ? `HULAM Barangay 10 Deposit & Rental #${requestId} - ${itemName}`
    : `HULAM Barangay 10 Refundable Deposit #${requestId} - ${itemName}`;

  const encodedAuth = btoa(`${paymongoKey}:`);
  let paymongoRes: Response;
  try {
    paymongoRes = await fetch('https://api.paymongo.com/v1/checkout_sessions', {
      method: 'POST',
      headers: {
        Authorization: `Basic ${encodedAuth}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        data: {
          attributes: {
            billing: {
              name: account.full_name,
              email: account.email,
            },
            send_email_receipt: true,
            show_description: true,
            show_line_items: true,
            description: checkoutDescription,
            line_items: lineItems,
            payment_method_types: ['gcash'],
            reference_number: `HULAM-TX-${txId}`,
            success_url: successUrl,
            cancel_url: cancelUrl,
            metadata: {
              transaction_id: String(txId),
              request_id: String(requestId),
            },
          },
        },
      }),
    });
  } catch {
    await admin.rpc('release_paymongo_checkout_claim', { p_transaction_id: txId });
    return json(502, { error: 'PayMongo checkout creation failed' });
  }

  if (!paymongoRes.ok) {
    const detail = await paymongoRes.text();
    console.error(`PayMongo checkout creation failed (${paymongoRes.status}): ${detail.slice(0, 500)}`);
    await admin.rpc('release_paymongo_checkout_claim', { p_transaction_id: txId });
    return json(502, { error: 'PayMongo checkout creation failed. Please try again.' });
  }

  const paymongoJson = await paymongoRes.json();
  const checkoutId = paymongoJson?.data?.id as string | undefined;
  const checkoutUrl = paymongoJson?.data?.attributes?.checkout_url as string | undefined;
  if (!checkoutId || !checkoutUrl) {
    await admin.rpc('release_paymongo_checkout_claim', { p_transaction_id: txId });
    return json(502, { error: 'PayMongo returned an incomplete checkout session' });
  }

  const { error: updateError } = await admin.rpc('finalize_paymongo_checkout', {
    p_transaction_id: txId,
    p_checkout_id: checkoutId,
    p_checkout_url: checkoutUrl,
  });

  if (updateError) {
    return json(500, { error: 'Failed to save checkout session reference' });
  }

  return json(200, {
    checkout_id: checkoutId,
    checkout_url: checkoutUrl,
    deposit_amount: depositAmount,
    agreed_rental_fee: rentalFee,
    service_fee: serviceFee,
    total_amount: Number((depositAmount + rentalFee + serviceFee).toFixed(2)),
  });
});
