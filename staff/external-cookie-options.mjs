import {externalDisplayProducts,externalAddQuantity,externalFavoriteProducts,teaCanIds,ASSORTED_TEA} from './external-favorites.mjs?v=20261217-croissant-flavors';
import {inputQuantity} from './packing.mjs?v=20261122-cookie-pieces';

// Input choices share canonical product IDs; production and stock remain in pieces.
export const externalDubaiFlavors=['chewy','sheet-70441a15e7','sheet-1f39626328','sheet-9ea75322e4','dubai-black-sesame','dubai-crack-chocolate'];
const flavorNames=['오리지널','마차','인절미','쑥','흑임자','크랙초코'];
const englishNames=['Original','Matcha','Injeolmi','Mugwort','Black Sesame','Crack Chocolate'];
export function externalRequestFavorites(catalog){
 const favorites=externalFavoriteProducts(catalog),ids=new Set(favorites.map(p=>p.id));
 return [...favorites,...catalog.filter(p=>externalDubaiFlavors.includes(p.id)&&p.active!==false&&!p.archived&&!ids.has(p.id))];
}
export function externalPieceProduct(p,lang='ko'){
 const index=externalDubaiFlavors.indexOf(p?.id);
 if(index<0)return p;
 return {...p,order_unit:lang==='en'?'Piece':'개 · 낱개',quantity_factor:1,
  name_ko:flavorNames[index]+' 두쫀쿠 · 낱개',name_en:englishNames[index]+' Dubai Chewy Cookie · Piece'};
}
export function externalRequestProducts(items,lang='ko',{favorites=false}={}){
 const base=externalTeaOrder(externalDisplayProducts(items,lang)).filter(p=>p.id!=='external-crack-half-box');
 const cookie=p=>externalDubaiFlavors.includes(p.id)||(p.category==='디저트'&&p.subgroup==='쿠키');
 const cookies=base.filter(cookie);if(!cookies.length)return externalRelatedOrder(base);
 const flavors=externalDubaiFlavors.flatMap(id=>{const p=cookies.find(p=>p.id===id);return p?[p]:[];});
 const pieces=flavors.map(p=>externalPieceProduct(p,lang));
 const boxes=flavors.map(p=>({...p,id:'external-box-'+p.id,source_product_id:p.id,quantity_factor:64,order_unit:lang==='en'?'Box':'박스',name_ko:flavorNames[externalDubaiFlavors.indexOf(p.id)]+' 두쫀쿠 · 박스 (64개)',name_en:englishNames[externalDubaiFlavors.indexOf(p.id)]+' Dubai Chewy Cookie · Box (64 pcs)'}));
 const others=cookies.filter(p=>!externalDubaiFlavors.includes(p.id));
 const crunchy=others.filter(p=>p.id==='pantry-cookie-set');
 const sorted=[...pieces,...boxes,...crunchy,...others.filter(p=>p.id!=='pantry-cookie-set')];
 const result=[];let inserted=false;
 for(const p of base){if(cookie(p)){if(!inserted){result.push(...sorted);inserted=true;}}else result.push(p);}
 return externalRelatedOrder(favorites?[...result.filter(p=>!externalDubaiFlavors.includes(p.source_product_id||p.id)),...pieces,...boxes]:result);
}
export function externalRequestInput(p,raw){
 if(Number(p.quantity_factor)!==64)return inputQuantity(p,raw);
 const n=Number(raw);
 if(raw===''||!Number.isFinite(n)||n<0||!Number.isInteger(n*2)||n*64>100000)throw Error('INVALID_QUANTITY');
 return n;
}
export function externalRequestTotal(options,values,source){
 let quantity=0;
 for(const p of options.filter(p=>(p.source_product_id||p.id)===source)){
  const raw=values[p.id]??0;if(raw===''||Number(raw)===0)continue;
  quantity+=externalAddQuantity(p,externalRequestInput(p,raw)).quantity;
 }
 if(!Number.isSafeInteger(quantity)||quantity>100000)throw Error('INVALID_QUANTITY');
 return quantity;
}

// Keep tea cans directly after fruit cans, without moving unrelated products.
export function externalTeaOrder(items){
 const fruitIds=['sheet-92360ca4c8','sheet-c5a9813f13'];
 const tea=p=>p.id===ASSORTED_TEA||teaCanIds.includes(p.id);
 const fruit=fruitIds.flatMap(id=>items.filter(p=>p.id===id));
 if(!fruit.length||!items.some(tea))return items;
 const moved=p=>fruitIds.includes(p.id)||tea(p);
 const anchor=items.findIndex(p=>fruitIds.includes(p.id));
 const position=items.slice(0,anchor).filter(p=>!moved(p)).length;
 const rest=items.filter(p=>!moved(p));
 rest.splice(position,0,...fruit,...items.filter(tea));
 return rest;
}

export function externalRelatedOrder(items){
 function afterLast(rows,ids,anchor){
  const tails=ids.flatMap(id=>rows.filter(p=>p.id===id));if(!tails.length)return rows;
  const rest=rows.filter(p=>!ids.includes(p.id));let last=-1;
  rest.forEach((p,i)=>{if(anchor(p))last=i;});if(last<0)return rows;
  rest.splice(last+1,0,...tails);return rest;
 }
 let rows=afterLast(items,['sourdough-black-sesame','montblanc-sourdough-set'],p=>p.subgroup==='사워도우'||p.id.startsWith('sourdough-'));
 rows=afterLast(rows,['tiramisu-earl-grey','tiramisu-taro'],p=>p.subgroup==='티라미수');
 return afterLast(rows,['item-df298e49-8bf2-4060-b7ce-c3be0c703bdd'],p=>p.id==='pantry-cookie-set');
}
