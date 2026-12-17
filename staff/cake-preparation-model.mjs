// Pickup date is the reserved cake's dispatch date. Walk-in cakes retain order delivery_date.
const clean=s=>String(s||'').replace(/\\/g,'').replace(/[“”″]/g,'"').trim();
const sizePattern=/(\d+(?:\.\d+)?)\s*(?:-\s*)?(?:inch(?:es)?|in\b|인치|")/i;
export function cakeItem(item){
 const name=clean(item.name),options=(item.options||[]).map(o=>({label:clean(o.label),value:clean(o.value)}));
 const sizeOption=options.find(o=>/size|크기|사이즈/i.test(o.label)),match=(sizeOption?.value||'').match(sizePattern)||name.match(sizePattern);
 if(!match&&!/cake|케이크|케익|strawberry milk|honey milk|matcha strawberry|white christmas|matcha christmas|merry pup/i.test(name))return null;
 const size=match?Number(match[1]):null;
 const flavor=name.replace(/\s*[-–—]?\s*(?:small\s*\(|medium\s*\(|large\s*\()?\d+(?:\.\d+)?\s*(?:-\s*)?(?:inch(?:es)?|in\b|인치|")\)?\s*$/i,'').trim()||name;
 const recipe=options.filter(o=>!/size|크기|사이즈|message|letter|inscription|text|문구|메시지|메세지/i.test(o.label)).sort((a,b)=>(a.label+a.value).localeCompare(b.label+b.value));
 const aliases={'strawberry milk':['딸기 밀크','Strawberry Milk'],'honey milk':['허니 밀크','Honey Milk'],'matcha strawberry':['말차 딸기','Matcha Strawberry']},label=aliases[flavor.toLowerCase()]||[flavor,flavor];
 return {name,flavor,flavorKo:label[0],flavorEn:label[1],size,quantity:Number(item.quantity)||0,recipe,key:JSON.stringify([flavor.toLowerCase(),recipe])};
}
export function cakeLines(reservations=[],shipments=[]){
 const byId=new Map(shipments.map(s=>[String(s.source_order_id),s])),out=[];
 for(const r of reservations){if(!['processing','completed'].includes(r.status))continue;const shipment=byId.get(String(r.source_order_id));
  for(const [index,item] of (r.items||[]).entries()){const cake=cakeItem(item);if(!cake||cake.quantity<=0)continue;const current=shipment?.source_hash===r.content_hash,check=current?shipment.checks?.[index]:null;
   out.push({...cake,index,reservation:r,shipment,check,checked:check?.checked===true,actual:check?.checked===true?Number(check.quantity):cake.quantity,finalized:!!shipment?.finalized_at,changedAfterFinalization:!!shipment?.finalized_at&&!current});
  }
 }
 return out;
}
export function cakeGroups(lines){const map=new Map();for(const line of lines){let group=map.get(line.key);if(!group){group={key:line.key,flavorKo:line.flavorKo,flavorEn:line.flavorEn,recipe:line.recipe,lines:[],sizes:{},total:0};map.set(line.key,group);}group.lines.push(line);const size=line.size??'unknown';group.sizes[size]=(group.sizes[size]||0)+line.quantity;group.total+=line.quantity;}return [...map.values()];}
export function cakeCount(reservations){return cakeLines(reservations).reduce((sum,i)=>sum+i.quantity,0);}
export function cakeDispatchDate(reservation){return reservation.pickup_date;}
export function cakePendingForStore(data,store){return cakeLines(data?.reservations,data?.shipments).filter(l=>l.reservation.store_id===store&&!l.finalized);}
export function cakeReferences(lines){return [...new Map(lines.map(l=>[String(l.reservation.source_order_id),{source_order_id:l.reservation.source_order_id,source_hash:l.reservation.content_hash,revision:Number(l.shipment?.revision||0)}])).values()].sort((a,b)=>a.source_order_id-b.source_order_id);}
export function splitCakeChecks(lines,quantity,checked=true){
 if(!Number.isInteger(quantity)||quantity<0||quantity>lines.reduce((n,l)=>n+l.quantity,0))throw Error('CAKE_QUANTITY_INVALID');
 let left=quantity;return lines.map(l=>{const q=Math.min(left,l.quantity);left-=q;return {source_order_id:l.reservation.source_order_id,source_hash:l.reservation.content_hash,revision:Number(l.shipment?.revision||0),item_index:l.index,quantity:q,checked};});
}
