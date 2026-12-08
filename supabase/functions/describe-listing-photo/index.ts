// Drafts an equipment listing description from a photo using an NVIDIA-hosted
// vision model (build.nvidia.com, OpenAI-compatible API).
// Secrets required:
//   supabase secrets set NVIDIA_API_KEY=nvapi-...
//   (SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided automatically.)
// Optional:
//   supabase secrets set NVIDIA_VISION_MODEL=nvidia/nemotron-3.5-super-vl-120b-a12b
//
// The NVIDIA free tier is for development/testing only (about 40 requests per
// minute, limited credits). The app treats any failure here as "type it
// yourself", so listing creation never depends on this function.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.49.1';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const NVIDIA_URL = 'https://integrate.api.nvidia.com/v1/chat/completions';
const DEFAULT_MODEL = 'nvidia/nemotron-3.5-super-vl-120b-a12b';
// ~750 KB of image bytes once base64-encoded; the app sends a small JPEG.
const MAX_BASE64_LENGTH = 1_000_000;
const ALLOWED_TYPES = new Set(['image/jpeg', 'image/png']);
const MAX_DESCRIPTION_LENGTH = 600;

const PROMPT = [
  'You help residents of a Philippine barangay list equipment that neighbors can borrow or rent.',
  'Look at the photo and write a short listing description (2 to 4 sentences, under 500 characters).',
  'Say what the item is, its visible condition, and any visible accessories or parts.',
  'Only describe what you can actually see. Do not guess brand, price, age, or specs you cannot see.',
  'Do not include greetings, prices, contact details, or markdown.',
  'If the photo does not show a usable item, reply with exactly: NO_ITEM',
].join(' ');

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
  const nvidiaKey = Deno.env.get('NVIDIA_API_KEY');
  const model = Deno.env.get('NVIDIA_VISION_MODEL') || DEFAULT_MODEL;
  if (!supabaseUrl || !serviceKey || !nvidiaKey) {
    return json(503, { error: 'Photo description is not set up yet. Please type a description.' });
  }

  const token = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '').trim();
  if (!token) {
    return json(401, { error: 'Sign in required' });
  }

  let body: { image_base64?: unknown; content_type?: unknown };
  try {
    body = await req.json();
  } catch {
    return json(400, { error: 'Invalid JSON request body' });
  }

  const imageBase64 = typeof body.image_base64 === 'string' ? body.image_base64.trim() : '';
  const contentType = typeof body.content_type === 'string' ? body.content_type : 'image/jpeg';
  if (!imageBase64 || !/^[A-Za-z0-9+/=]+$/.test(imageBase64)) {
    return json(400, { error: 'A photo is required' });
  }
  if (imageBase64.length > MAX_BASE64_LENGTH) {
    return json(413, { error: 'Photo is too large' });
  }
  if (!ALLOWED_TYPES.has(contentType)) {
    return json(400, { error: 'Photo must be JPEG or PNG' });
  }

  // Only active resident accounts may spend the shared NVIDIA quota.
  const admin = createClient(supabaseUrl, serviceKey);
  const { data: userData, error: authError } = await admin.auth.getUser(token);
  if (authError || !userData?.user) {
    return json(401, { error: 'Invalid session' });
  }
  const { data: account } = await admin
    .from('user_accounts')
    .select('user_id')
    .eq('auth_user_id', userData.user.id)
    .eq('account_status', 'active')
    .maybeSingle();
  if (!account) {
    return json(403, { error: 'Active resident account required' });
  }

  let upstream: Response;
  try {
    upstream = await fetch(NVIDIA_URL, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${nvidiaKey}`,
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify({
        model,
        // Reasoning models (e.g. Nemotron) spend tokens thinking before they
        // answer, so leave room and ask them not to think out loud.
        max_tokens: 1024,
        temperature: 0.2,
        messages: [
          { role: 'system', content: '/no_think' },
          {
            role: 'user',
            content: [
              { type: 'text', text: PROMPT },
              {
                type: 'image_url',
                image_url: { url: `data:${contentType};base64,${imageBase64}` },
              },
            ],
          },
        ],
      }),
      signal: AbortSignal.timeout(30_000),
    });
  } catch (error) {
    console.error('NVIDIA request failed', error);
    return json(502, { error: 'Could not reach the photo description service. Please type a description.' });
  }

  if (upstream.status === 429) {
    return json(429, { error: 'Photo description is busy right now. Try again in a minute or type a description.' });
  }
  if (!upstream.ok) {
    console.error('NVIDIA error', upstream.status, await upstream.text().catch(() => ''));
    return json(502, { error: 'Photo description failed. Please type a description.' });
  }

  const result = await upstream.json().catch(() => null);
  const raw = result?.choices?.[0]?.message?.content;
  const text = typeof raw === 'string'
    ? raw
      .replace(/<think>[\s\S]*?<\/think>/gi, '')
      .replace(/[*#`]/g, '')
      .replace(/\s+/g, ' ')
      .trim()
    : '';

  if (!text || /^NO_ITEM\.?$/i.test(text)) {
    console.error('NVIDIA gave no usable description', result?.choices?.[0]?.finish_reason, String(raw ?? '').slice(0, 300));
    return json(422, { error: 'Could not recognize an item in that photo. Try a clearer photo or type a description.' });
  }

  return json(200, { description: text.slice(0, MAX_DESCRIPTION_LENGTH) });
});
