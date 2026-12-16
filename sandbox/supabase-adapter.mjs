// Pass separate Supabase server clients. Never set the database service key on userClient.
export function sandboxFeeDependencies({ userClient, serviceClient }) {
  if (userClient === serviceClient) throw Error('Checkout requires separate auth contexts');
  async function rpc(client, name, args) {
    const {data,error} = await client.rpc(name,args);
    if (error) throw Error('Sandbox fee request failed');
    return data;
  }
  function map(row, idKey) {
    if (!row) return null;
    return {id:row[idKey],amount:row.amount,currency:row.currency,sessionId:row.session_id};
  }
  return {
    async getAuthorizedQuote(school,invoice) {
      const rows = await rpc(userClient,'sandbox_fee_quote',{p_school:school,p_invoice:invoice});
      return rows?.length === 1 ? map(rows[0],'quote_id') : null;
    },
    async bindSession(quote,session) {
      return rpc(serviceClient,'sandbox_fee_bind',{p_quote:quote,p_session:session});
    },
    async findStoredQuote(quote) {
      const rows = await rpc(serviceClient,'sandbox_fee_lookup',{p_quote:quote});
      return rows?.length === 1 ? map(rows[0],'id') : null;
    },
    async reconcile(record) {
      return rpc(serviceClient,'sandbox_fee_reconcile',{
        p_quote:record.quoteId,p_session:record.sessionId,p_event:record.eventId,
        p_intent:record.intentId,p_amount:record.amount,p_currency:record.currency,
        p_livemode:record.livemode,
      });
    },
  };
}
