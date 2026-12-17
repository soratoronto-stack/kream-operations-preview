import {recipientKey,recipientLabel} from './external-request-logic.mjs?v=20261216-external-factory-flow';
// Keep the external shipment as the source of truth; do not create a second order.
export const isYorkMillsDestination=value=>/^(?:york\s*mills\s*(?:galleria|\(g\))?|galleria\s*[·-]?\s*york\s*mills|욕밀스?\s*갤러리아)$/i.test(String(value||'').trim());
export function externalPreparationStore(s){const k=recipientKey(s);return ['galleria-ktown','galleria-yorkmills'].includes(k)?k:'external-'+k+(k==='other'?'-'+encodeURIComponent(s.destination):'');}
export function externalPreparationOrders(shipments,date){
 return [...new Map(shipments.filter(s=>s.dispatch_date===date&&s.status==='ready').map(s=>[s.id,s])).values()].map(s=>({
  id:s.id,store_id:externalPreparationStore(s),destination:recipientLabel(s),delivery_date:s.dispatch_date,status:'submitted',source_kind:'external',created_at:s.created_at,note:s.note,
  kream_order_items:s.items.map(i=>({...i})),kream_dispatches:[]
 }));
}
export async function verifyExternalDispatch(db,payload){
 const result=await db.from('kream_external_dispatches').select('id,status,actual_items').eq('id',payload.request_id).single();
 if(result.error)throw result.error;
 const canonical=items=>JSON.stringify([...items].map(({product_id,quantity})=>({product_id,quantity:Number(quantity)})).sort((a,b)=>a.product_id.localeCompare(b.product_id)));
 if(result.data?.status!=='dispatched'||canonical(result.data.actual_items||[])!==canonical(payload.actual_items))throw Error('EXTERNAL_DISPATCH_UNVERIFIED');
}
