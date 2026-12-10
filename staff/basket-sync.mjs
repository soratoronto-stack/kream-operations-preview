// Keep edits made during a save; incorporate colleagues' changes to untouched fields.
export function reconcileBasketSave(sent,current,saved){
 const amounts=items=>new Map((items||[]).map(i=>[i.product_id,Number(i.quantity)]));
 const before=amounts(sent.items),now=amounts(current.items),merged=amounts(saved.items);
 for(const id of new Set([...before.keys(),...now.keys()]))if((before.get(id)||0)!==(now.get(id)||0)){
  const q=now.get(id)||0;if(q>0)merged.set(id,q);else merged.delete(id);
 }
 const items=[...merged].map(([product_id,quantity])=>({product_id,quantity}));
 const note=current.note!==sent.note?current.note:saved.note;
 const delivery_date=current.delivery_date!==sent.delivery_date?current.delivery_date:saved.delivery_date;
 const canonical=rows=>JSON.stringify(rows.map(i=>[i.product_id,Number(i.quantity)]).sort((a,b)=>a[0].localeCompare(b[0])));
 return {items,note,delivery_date,dirty:canonical(items)!==canonical(saved.items)||note!==saved.note||delivery_date!==saved.delivery_date};
}
