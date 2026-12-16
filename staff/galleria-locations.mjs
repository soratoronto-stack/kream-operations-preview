export const galleriaLocations=[{id:'galleria-ktown',label:'K-town(G)'},{id:'galleria-yorkmills',label:'York Mills(G)'}];
export function allowedGalleriaLocations(profile){
 if(!profile?.active||profile.access_blocked)return [];
 return galleriaLocations.filter(s=>['owner','factory'].includes(profile.role)||profile.general_manager||(profile.store_ids||[]).includes(s.id));
}
export const galleriaLocationLabel=id=>galleriaLocations.find(s=>s.id===id)?.label||id;
export function galleriaDrafts(){const entries=new Map();return {get(store,date){const key=JSON.stringify([store,date]);if(!entries.has(key))entries.set(key,{quantities:{},note:''});return entries.get(key);},clear(store,date){entries.delete(JSON.stringify([store,date]));}};}
