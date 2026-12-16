// Sandbox protocol only. No network handler, provider secret, or ledger mutation.
export function checkoutRequest(quote) {
  if (!quote || !/^[0-9a-f-]{36}$/i.test(quote.id) ||
      !Number.isSafeInteger(quote.amount) || quote.amount < 1 ||
      !['gbp','usd','eur'].includes(quote.currency)) throw Error('Invalid server quote');
  return {mode:'payment', payment_method_types:['card'], client_reference_id:quote.id,
    line_items:[{quantity:1,price_data:{currency:quote.currency,
      unit_amount:quote.amount,product_data:{name:'School invoice sandbox'}}}]};
}
export async function verifiedPayment(raw, header, config, deps) {
  if (!config?.sandbox || !config.signingSecret?.startsWith('whsec_') ||
      !config.providerKey?.startsWith('sk_test_')) throw Error('Sandbox not configured');
  // Pass exact bytes to Stripe SDK constructEventAsync, retaining its time tolerance.
  const ev=await deps.verifySignature(raw,header,config.signingSecret);
  if(ev.livemode!==false || ev.type!=='checkout.session.completed') return null;
  const id=ev.data?.object?.id;
  if(!/^cs_test_[A-Za-z0-9]+$/.test(id??'') || !/^evt_[A-Za-z0-9]+$/.test(ev.id??'')) throw Error('Invalid sandbox event');
  const result=await deps.retrieveSession(id,config.providerKey);
  if(result.id!==id || result.livemode!==false || result.status!=='complete' ||
     result.payment_status!=='paid' || result.mode!=='payment') return null;
  const quote=await deps.findStoredQuote(result.client_reference_id);
  checkoutRequest(quote);
  if(quote.id!==result.client_reference_id || quote.sessionId!==id ||
     result.amount_total!==quote.amount || result.currency!==quote.currency ||
     !/^pi_[A-Za-z0-9]+$/.test(result.payment_intent??'')) throw Error('Checkout does not match quote');
  return {eventId:ev.id,sessionId:id,intentId:result.payment_intent,quoteId:quote.id,
    amount:quote.amount,currency:quote.currency};
}
