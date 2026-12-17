// Frequent external-dispatch products from the receiving and new-product sheets.
// Canonical IDs keep quantities linked to the existing catalog and production.
export const EXTERNAL_FAVORITES='external-favorites';
export const ASSORTED_TEA='canned-tea-assorted';
export const CRACK_COOKIE='dubai-crack-chocolate';
export const teaCanIds=["sheet-7655afbe86", "sheet-0e5e29bb57", "sheet-cb222a16d6", "sheet-9c60391dcb", "sheet-a336021cf6", "sheet-a37e9cb48f", "sheet-700f07661f", "canned-blueberry-tea", "canned-toasted-rice-matcha", "canned-mango-rooibos", "canned-jeju-hallabong", "canned-lemon-tea", "midland-sheet-canned-vitamin-balance", "midland-sheet-canned-peppermint-yuza", "midland-sheet-canned-rooibos", "midland-sheet-canned-rooibos-yuza", "midland-sheet-canned-immune-support", "canned-lemony-ginger", "canned-light-day", "canned-blooming-day"];
export const externalFavoriteIds=["sourdough-plain", "sourdough-fig", "sourdough-kimchi", "sourdough-mugwort", "sourdough-double-chocolate", "sourdough-basil-tomato", "sourdough-olive", "sheet-5e65459382", "sheet-fc126433db", "sheet-de03fcb009", "sheet-790ead2a5b", "sheet-d4673975bb", "sheet-eff3f8ae0f", "sheet-eaba7a48b5", "sheet-92360ca4c8", "sheet-c5a9813f13", "canned-tea-assorted", "sheet-7655afbe86", "sheet-0e5e29bb57", "sheet-cb222a16d6", "sheet-9c60391dcb", "sheet-a336021cf6", "sheet-a37e9cb48f", "sheet-700f07661f", "canned-blueberry-tea", "canned-toasted-rice-matcha", "canned-mango-rooibos", "canned-jeju-hallabong", "canned-lemon-tea", "midland-sheet-canned-vitamin-balance", "midland-sheet-canned-peppermint-yuza", "midland-sheet-canned-rooibos", "midland-sheet-canned-rooibos-yuza", "midland-sheet-canned-immune-support", "canned-lemony-ginger", "canned-light-day", "canned-blooming-day", "chewy", "sheet-70441a15e7", "sheet-1f39626328", "sheet-9ea75322e4", "sheet-64fa084fc2", "sheet-1e9121afc2", "sheet-9e339b09aa", "tiramisu", "sheet-52e962d056", "sheet-c42f92202d", "midland-sheet-tiramisu-matcha", "sheet-8beb781129", "sheet-81132cad4c", "midland-sheet-yogurt-blueberry", "midland-sheet-yogurt-green-grape", "pantry-cookie-set", "item-df298e49-8bf2-4060-b7ce-c3be0c703bdd", "montblanc-sourdough-set", "sourdough-black-sesame", "dubai-crack-chocolate", "tiramisu-earl-grey", "tiramisu-taro", "whole-mango-4", "item-e6524dd6-4734-44fb-82ad-e3eca10c4cb9"];
export function externalFavoriteProducts(catalog){const products=new Map(catalog.filter(p=>p.active!==false&&!p.archived).map(p=>[p.id,p]));return [...new Set(externalFavoriteIds)].flatMap(id=>products.has(id)?[products.get(id)]:[]);}
// The half-box is an input option, not a second stock/production product.
export function externalDisplayProducts(items,lang='ko'){
 const ordered=items.filter(p=>p.id!==ASSORTED_TEA),assorted=items.find(p=>p.id===ASSORTED_TEA);if(assorted){const firstTea=ordered.findIndex(p=>teaCanIds.includes(p.id));ordered.splice(items.every(p=>p.subgroup==='캔 음료')||firstTea<0?0:firstTea,0,assorted);}
 return ordered.flatMap(p=>p.id===CRACK_COOKIE?[p,{...p,id:'external-crack-half-box',source_product_id:p.id,quantity_factor:32,order_unit:lang==='en'?'half-box':'반박스',name_ko:p.name_ko+' · 반박스 (32개)',name_en:p.name_en+' · Half box (32 pcs)'}]:[p]);
}
export function externalAddQuantity(p,q){
 const quantity=Number(q)*Number(p.quantity_factor||1);
 if(!Number.isSafeInteger(quantity)||quantity<1||quantity>100000)throw Error('INVALID_QUANTITY');
 return {product_id:p.source_product_id||p.id,quantity};
}

export function externalSubgroupOrder(preferred=[]){
 const dessert=['홀케이크','레어 치즈케이크','푸딩','요거트 쇼트케이크','티라미수','미니 크루아상','쿠키'].map(s=>JSON.stringify(['디저트',s]));
 return [...dessert,...preferred.filter(k=>!dessert.includes(k))];
}
