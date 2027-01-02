export type FixItPromptOptions={title?:string;label?:string;initialValue?:string;placeholder?:string;multiline?:boolean;inputType?:'text'|'date'|'datetime-local'|'number';required?:boolean;confirmLabel?:string;cancelLabel?:string;helpText?:string;min?:string;max?:string;step?:string};

let dialogSequence=0;

/** Responsive, accessible in-page input dialog. Date and date-time fields use the device calendar/time picker. */
export function fixitPrompt(message:string,defaultValue='',options:FixItPromptOptions={}):Promise<string|null>{
 return new Promise(resolve=>{
  const opener=document.activeElement instanceof HTMLElement?document.activeElement:null;
  const id=`fixit-dialog-${++dialogSequence}`;
  const previousOverflow=document.body.style.overflow;
  const overlay=document.createElement('div');overlay.className='fixit-dialog-backdrop';overlay.setAttribute('role','presentation');
  const dialog=document.createElement('section');dialog.className='fixit-dialog';dialog.id=id;dialog.tabIndex=-1;dialog.setAttribute('role','dialog');dialog.setAttribute('aria-modal','true');
  const title=document.createElement('h2');title.id=`${id}-title`;title.textContent=options.title||'Enter details';dialog.setAttribute('aria-labelledby',title.id);
  const description=document.createElement('p');description.id=`${id}-description`;description.className='fixit-dialog-description';description.textContent=message;dialog.setAttribute('aria-describedby',description.id);
  const label=document.createElement('label');label.className='fixit-dialog-label';label.textContent=options.label||'Your response';
  const field=options.multiline?document.createElement('textarea'):document.createElement('input');
  if(field instanceof HTMLInputElement){field.type=options.inputType||'text';if(options.min!==undefined)field.min=options.min;if(options.max!==undefined)field.max=options.max;if(options.step!==undefined)field.step=options.step;}
  field.className='fixit-dialog-field';field.value=defaultValue;field.placeholder=options.placeholder||'';field.autocomplete='off';if(options.required)field.required=true;
  label.appendChild(field);
  const help=document.createElement('small');help.id=`${id}-help`;help.className='fixit-dialog-help';help.textContent=options.helpText||'';
  const error=document.createElement('small');error.id=`${id}-error`;error.className='fixit-dialog-error';error.setAttribute('role','alert');error.hidden=true;
  field.setAttribute('aria-describedby',[description.id,help.id,error.id].join(' '));
  const actions=document.createElement('div');actions.className='fixit-dialog-actions';
  const cancel=document.createElement('button');cancel.type='button';cancel.className='btn btn-outline';cancel.textContent=options.cancelLabel||'Cancel';
  const submit=document.createElement('button');submit.type='button';submit.className='btn btn-primary';submit.textContent=options.confirmLabel||'Save';
  actions.append(cancel,submit);dialog.append(title,description,label,help,error,actions);overlay.appendChild(dialog);document.body.appendChild(overlay);document.body.style.overflow='hidden';
  let finished=false;
  const finish=(value:string|null)=>{if(finished)return;finished=true;document.removeEventListener('keydown',onKey,true);overlay.remove();document.body.style.overflow=previousOverflow;resolve(value);requestAnimationFrame(()=>opener?.isConnected&&opener.focus())};
  const focusable=()=>Array.from(dialog.querySelectorAll<HTMLElement>('button:not([disabled]),input:not([disabled]),textarea:not([disabled]),select:not([disabled]),[tabindex]:not([tabindex="-1"])')).filter(node=>!node.hidden);
  const onKey=(event:KeyboardEvent)=>{
   if(event.key==='Escape'){event.preventDefault();finish(null);return;}
   if(event.key==='Tab'){
    const nodes=focusable();
    if(!nodes.length){event.preventDefault();dialog.focus();return;}
    const first=nodes[0],last=nodes[nodes.length-1];
    const active=document.activeElement;
    if(!dialog.contains(active)){
      event.preventDefault();
      (event.shiftKey?last:first).focus();
      return;
    }
    if(event.shiftKey&&active===first){
      event.preventDefault();
      last.focus();
    }else if(!event.shiftKey&&active===last){
      event.preventDefault();
      first.focus();
    }
  }
   if(event.key==='Enter'&&field instanceof HTMLInputElement){event.preventDefault();submit.click();}
  };
  const showError=(text:string)=>{error.textContent=text;error.hidden=false;field.setAttribute('aria-invalid','true');field.focus();};
  const clearError=()=>{error.textContent='';error.hidden=true;field.removeAttribute('aria-invalid');};
  field.addEventListener('input',clearError);
  cancel.addEventListener('click',()=>finish(null));
  overlay.addEventListener('click',event=>{if(event.target===overlay)finish(null)});
  submit.addEventListener('click',()=>{
   if(options.required&&!field.value.trim()){showError('This field is required.');return;}
   if(field instanceof HTMLInputElement&&!field.checkValidity()){showError(field.validationMessage||'Enter a valid value.');return;}
   finish(field.value);
  });
  document.addEventListener('keydown',onKey,true);
  requestAnimationFrame(()=>field.focus());
 });
}
