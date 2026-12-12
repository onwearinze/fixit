import {useState} from 'react';
import {supabase} from '../lib/supabase';

export function WithdrawalPinSetup({flash}:{flash:(message:string)=>void}){
 const [pin,setPin]=useState(''),[confirm,setConfirm]=useState(''),[busy,setBusy]=useState(false),[visible,setVisible]=useState(false);
 async function save(){
  if(!supabase||busy)return;
  if(!/^\d{4}$/.test(pin)){flash('Enter exactly four digits for your PIN.');return}
  if(pin!==confirm){flash('The PIN entries do not match.');return}
  setBusy(true);
  const {data,error}=await supabase.rpc('set_my_withdrawal_pin',{p_pin:pin,p_confirm_pin:confirm});
  setBusy(false);
  if(error){flash(error.message);return}
  setPin('');setConfirm('');setVisible(false);flash(data?.message||'Withdrawal PIN saved.');
 }
 return <section className="community-ledger withdrawal-pin">
  <h3>Withdrawal security PIN</h3>
  <p className="muted">Set a four-digit PIN for future eligible internal withdrawals. Your PIN is hashed on the server and is never stored in readable form. Withdrawals are not enabled in this release.</p>
  <label>Four-digit PIN<input type="password" inputMode="numeric" autoComplete="new-password" maxLength={4} value={pin} onChange={e=>setPin(e.target.value.replace(/\D/g,'').slice(0,4))} placeholder="••••"/></label>
  <label>Confirm PIN<input type="password" inputMode="numeric" autoComplete="new-password" maxLength={4} value={confirm} onChange={e=>setConfirm(e.target.value.replace(/\D/g,'').slice(0,4))} placeholder="••••"/></label>
  <button className="btn btn-primary btn-small" disabled={busy||pin.length!==4||confirm.length!==4} onClick={()=>void save()}>{busy?'Saving securely…':'Set / reset PIN'}</button>
  <small className="muted">For setup or reset, your email must be verified and you must have signed in again within the last 10 minutes. Five incorrect verification attempts trigger a temporary lockout.</small>
 </section>
}
