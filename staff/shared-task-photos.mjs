export const OPS_PHOTO_BUCKET='kream-ops-photos';
export async function prepareDiscussionPhoto(file){
 if(!file||!file.type.startsWith('image/')||file.size>25*1024*1024)throw Error('OPS_PHOTO_FORMAT');
 let source,url;
 try{
  if(typeof createImageBitmap==='function'){try{source=await createImageBitmap(file);}catch{}}
  if(!source){url=URL.createObjectURL(file);source=await new Promise((resolve,reject)=>{const img=new Image();img.onload=()=>resolve(img);img.onerror=()=>reject(Error('OPS_PHOTO_FORMAT'));img.src=url;});}
  const w=source.width||source.naturalWidth,h=source.height||source.naturalHeight;if(!w||!h)throw Error('OPS_PHOTO_FORMAT');
  const scale=Math.min(1,1600/Math.max(w,h)),canvas=document.createElement('canvas');canvas.width=Math.max(1,Math.round(w*scale));canvas.height=Math.max(1,Math.round(h*scale));
  const ctx=canvas.getContext('2d');if(!ctx)throw Error('OPS_PHOTO_FORMAT');ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(source,0,0,canvas.width,canvas.height);
  const encode=q=>new Promise(resolve=>canvas.toBlob(resolve,'image/jpeg',q));let blob=await encode(.86);if(blob?.size>2097152)blob=await encode(.65);if(!blob||blob.size>2097152)throw Error('OPS_PHOTO_FORMAT');
  return {id:crypto.randomUUID(),blob,url:URL.createObjectURL(blob),uploaded:false,object_path:null};
 }finally{source?.close?.();if(url)URL.revokeObjectURL(url);}
}
