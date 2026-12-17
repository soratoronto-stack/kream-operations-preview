// Display order only. Keep recipe groups, booking lines and quantity allocation intact.
const order=[/^(honeymilk|허니밀크)/,/^(strawberrymilk|딸기밀크|스트로베리밀크)/,/^(whitechristmas|화이트크리스마스)/,/^(matchastrawberry|마차딸기|말차딸기|마차스트로베리|말차스트로베리)/,/^(matchachristmas|마차크리스마스|말차크리스마스)/,/^(merrypup|merrypuff|메리펖|메리펍|메리퍼프)/];
export function cakeFlavorRank(item){const name=String(typeof item==='string'?item:item?.flavorEn||item?.flavorKo||item?.name||'').toLowerCase().replace(/[\s_–—-]/g,'');const index=order.findIndex(pattern=>pattern.test(name));return index<0?order.length:index;}
export const compareCakeFlavors=(a,b)=>cakeFlavorRank(a)-cakeFlavorRank(b);
