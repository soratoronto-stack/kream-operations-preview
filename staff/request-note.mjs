export const editingRequestNote=(doc=globalThis.document)=>['note','basketExtraRequests'].includes(doc?.activeElement?.id);
export const normalizeRequestNote=value=>String(value??'').normalize('NFKC').replace(/[\u2010-\u2015\u2212]/g,'-').replace(/[\u2018\u2019]/g,"'").replace(/[\u201C\u201D]/g,'"').replace(/[\u200B\u200C\u200D\uFEFF]/g,'').replace(/[\u2028\u2029]/g,'\n').replace(/\u2022/g,'-').replace(/\r\n?/g,'\n');
export const validRequestNote=value=>/^[\x20-\x7E\u00C0-\u024F\u1E00-\u1EFF\t\r\n]*$/.test(normalizeRequestNote(value));
export function assertRequestNote(value){if(!validRequestNote(value))throw Error('ORDER_NOTE_ENGLISH_ONLY');}
export const requestNoteMessage=t=>t('메모는 영문·숫자와 일반 기호로 작성해 주세요. 소수점, /, 괄호, 하이픈도 가능합니다. 한글과 이모지는 제외해 주세요.','Use English letters, numbers and punctuation, including decimals, /, parentheses and hyphens. Do not use Korean or emoji.');
export function bindRequestNote(input,{t,onChange=()=>{},onInvalid=()=>{},onBlur=()=>{},errorNode}={}){
 if(!input?.addEventListener)return;let accepted=input.value||'',composing=false;
 const message=requestNoteMessage(t);
 function feedback(rejected=false){const valid=validRequestNote(input.value);input.setCustomValidity?.(valid?'':message);input.setAttribute?.('aria-invalid',String(!valid));if(errorNode){errorNode.textContent=rejected||!valid?message:'';errorNode.hidden=!(rejected||!valid);}if(rejected)onInvalid(message);}
 function reject(event){event.preventDefault();feedback(true);}
 input.addEventListener('beforeinput',event=>{if(!event.isComposing&&!composing&&event.data!=null&&!validRequestNote(event.data))reject(event);});
 input.addEventListener('paste',event=>{const text=event.clipboardData?.getData('text');if(text!=null&&!validRequestNote(text))reject(event);});
 input.addEventListener('drop',event=>{const text=event.dataTransfer?.getData('text');if(text!=null&&!validRequestNote(text))reject(event);});
 function changed(event){if(composing||event?.isComposing)return;input.value=normalizeRequestNote(input.value);
  if(!validRequestNote(input.value)){
   // Existing notes are never silently rewritten. Allow deleting legacy text to correct it.
   if(String(event?.inputType||'').startsWith('delete')){accepted=input.value;feedback();onChange(input.value,false);return;}
   input.value=accepted;feedback(true);return;
  }
  accepted=input.value;feedback();onChange(accepted,true);
 }
 input.addEventListener('blur',()=>onBlur(input.value,validRequestNote(input.value)));
 input.addEventListener('compositionstart',()=>{composing=true;});input.addEventListener('compositionend',event=>{composing=false;changed(event);});input.addEventListener('input',changed);feedback();
}
