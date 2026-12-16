import { createHmac, timingSafeEqual } from 'node:crypto';
import { checkoutRequest, verifiedPayment } from './checkout-protocol.mjs';

const testSession = /^cs_test_[A-Za-z0-9]+$/;
const stripeOrigin = 'https://api.stripe.com';
const maxBytes = 256 * 1024;

function matchesExact(url, allowed) {
  const parsed = new URL(url);
  if (parsed.protocol !== 'https:' || parsed.username || parsed.password || parsed.hash ||
      !Array.isArray(allowed) || !allowed.includes(parsed.href)) throw Error('Return URL not approved');
  return parsed.href;
}

function assertTestKey(key) {
  if (!/^sk_test_[A-Za-z0-9_]+$/.test(key ?? '')) throw Error('Stripe test key required');
}

export function verifyStripeSignature(raw, header, secret, now = Date.now()) {
  if (!(raw instanceof Uint8Array) || !raw.length || raw.length > maxBytes ||
      typeof header !== 'string' || header.length > 8192 ||
      !/^whsec_[A-Za-z0-9_]+$/.test(secret ?? '')) throw Error('Invalid webhook signature');
  const parts = header.split(',').map(part => part.trim().split('='));
  const timestamps = parts.filter(([key]) => key === 't').map(([,value]) => value);
  if (timestamps.length !== 1 || !/^\d{1,11}$/.test(timestamps[0] ?? '') ||
      Math.abs(Math.floor(now / 1000) - Number(timestamps[0])) > 300) throw Error('Stale webhook');
  const mac = createHmac('sha256', secret).update(timestamps[0] + '.').update(raw).digest();
  if (!parts.some(([key, signature, extra]) => key === 'v1' && extra === undefined &&
      /^[0-9a-f]{64}$/i.test(signature ?? '') &&
      timingSafeEqual(mac, Buffer.from(signature, 'hex')))) throw Error('Invalid webhook signature');
  return JSON.parse(new TextDecoder('utf-8', {fatal:true}).decode(raw));
}

export function createStripeSandbox({ secretKey, webhookSecret, successUrl, cancelUrl,
  allowedReturnUrls, fetchImpl = globalThis.fetch, now = Date.now }) {
  assertTestKey(secretKey);
  if (!/^whsec_[A-Za-z0-9_]+$/.test(webhookSecret ?? '')) throw Error('Webhook signing secret required');
  const success = matchesExact(successUrl, allowedReturnUrls);
  const cancel = matchesExact(cancelUrl, allowedReturnUrls);

  async function request(path, init = {}) {
    const result = await fetchImpl(stripeOrigin + path, {
      ...init, redirect:'error', signal:AbortSignal.timeout(8000),
      headers:{...init.headers, Authorization:'Bearer ' + secretKey},
    });
    if (!result.ok) throw Error('Stripe sandbox request failed (' + result.status + ')');
    return result.json();
  }

  async function createSession(quote) {
    const intent = checkoutRequest(quote);
    const line = intent.line_items[0];
    const body = new URLSearchParams({
      mode:intent.mode, client_reference_id:intent.client_reference_id,
      'payment_method_types[0]':'card', 'line_items[0][quantity]':'1',
      'line_items[0][price_data][currency]':line.price_data.currency,
      'line_items[0][price_data][unit_amount]':String(line.price_data.unit_amount),
      'line_items[0][price_data][product_data][name]':line.price_data.product_data.name,
      success_url:success, cancel_url:cancel,
    });
    const response = await request('/v1/checkout/sessions', {
      method:'POST', body, headers:{
        'Content-Type':'application/x-www-form-urlencoded',
        'Idempotency-Key':'schools-sandbox-quote-' + quote.id,
      },
    });
    if (response.livemode !== false || !testSession.test(response.id ?? '') ||
        response.mode !== 'payment' || response.client_reference_id !== quote.id ||
        response.amount_total !== quote.amount || response.currency !== quote.currency ||
        response.status !== 'open' || typeof response.url !== 'string') throw Error('Invalid Stripe sandbox session');
    const hosted = new URL(response.url);
    if (hosted.origin !== 'https://checkout.stripe.com' || hosted.username || hosted.password ||
        !hosted.pathname.startsWith('/c/pay/' + response.id)) throw Error('Unexpected Stripe Checkout host');
    return {sessionId:response.id, url:hosted.href};
  }

  async function retrieveSession(id) {
    if (!testSession.test(id ?? '')) throw Error('Test session required');
    return request('/v1/checkout/sessions/' + id);
  }

  async function handleWebhook(raw, header, {findStoredQuote, reconcile}) {
    const validated = await verifiedPayment(raw, header,
      {sandbox:true, signingSecret:webhookSecret, providerKey:secretKey},
      {verifySignature:(payload, signature, secret) => verifyStripeSignature(payload,signature,secret,now()),
       retrieveSession, findStoredQuote});
    return validated ? reconcile({...validated, livemode:false}) : null;
  }

  // getAuthorizedQuote must call the database using the requesting guardian's verified JWT.
  // bindSession must execute through the server's backend-only database role.
  async function start({schoolId, invoiceId}, {getAuthorizedQuote, bindSession}) {
    const quote = await getAuthorizedQuote(schoolId, invoiceId);
    checkoutRequest(quote);
    if (quote.sessionId) {
      const existing = await retrieveSession(quote.sessionId);
      if (existing.livemode !== false || existing.id !== quote.sessionId ||
          existing.status !== 'open' || existing.mode !== 'payment' ||
          existing.client_reference_id !== quote.id || existing.amount_total !== quote.amount ||
          existing.currency !== quote.currency || typeof existing.url !== 'string') throw Error('No open test Checkout');
      const url = new URL(existing.url);
      if (url.origin !== 'https://checkout.stripe.com' || url.username || url.password ||
          !url.pathname.startsWith('/c/pay/' + quote.sessionId)) throw Error('Unexpected Stripe Checkout host');
      return {sessionId:quote.sessionId,url:url.href};
    }
    const session = await createSession(quote);
    if (await bindSession(quote.id,session.sessionId) !== true) throw Error('Test Checkout could not be bound');
    return session;
  }
  return { start, handleWebhook };
}
