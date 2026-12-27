import {useEffect,useRef,useState} from 'react';
import {supabase} from '../lib/supabase';

/** Account-wide AAL2 gate. Administrators must enrol a factor and verify it before using the account. */
export function MfaChallengeGate({flash,isAdmin=false}:{flash:(message:string)=>void;isAdmin?:boolean}){
 const [factorId,setFactorId]=useState(''),[challengeId,setChallengeId]=useState(''),[code,setCode]=useState(''),[qr,setQr]=useState(''),[secret,setSecret]=useState(''),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 const active=useRef(false);
 async function inspect(){
  if(!supabase||active.current)return;
  const {data:assurance,error}=await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  if(error||!assurance)return;
  if(assurance.currentLevel==='aal2'){active.current=false;setFactorId('');setChallengeId('');setQr('');setSecret('');setMessage('');return;}
  if(!isAdmin&&assurance.nextLevel!=='aal2')return;
  const {data:factors,error:factorError}=await supabase.auth.mfa.listFactors();
  if(factorError){setMessage(factorError.message);return;}
  const factor=factors?.totp?.find(item=>item.status==='verified');
  if(!factor){
   if(isAdmin&&!qr&&!active.current){active.current=true;setBusy(true);const {data:enroll,error:enrollError}=await supabase.auth.mfa.enroll({factorType:'totp',friendlyName:'FixIt Administrator Authenticator'});setBusy(false);if(enrollError){active.current=false;setMessage('Administrator authenticator setup failed: '+enrollError.message);return;}setFactorId(enroll.id);setQr(enroll.totp.qr_code);setSecret(enroll.totp.secret);setCode('');setMessage('Administrator accounts must enable an authenticator before continuing. Scan the QR code, then verify a six-digit code.');return;}
   setMessage(isAdmin?'Administrator authenticator setup is required to access this FixIt account.':'This account requires two-step verification, but no verified authenticator is available.');return;
  }
  active.current=true;setFactorId(factor.id);setBusy(true);
  const {data:challenge,error:challengeError}=await supabase.auth.mfa.challenge({factorId:factor.id});
  setBusy(false);
  if(challengeError){active.current=false;setMessage(challengeError.message);return;}
  setChallengeId(challenge.id);setCode('');setMessage('Enter the current six-digit code from your authenticator app to continue into FixIt.');
 }
 useEffect(()=>{
  if(!supabase)return;
  let live=true;const run=()=>window.setTimeout(()=>{if(live)void inspect()},0);run();
  const {data:{subscription}}=supabase.auth.onAuthStateChange((event,session)=>{if(!session){active.current=false;setFactorId('');setChallengeId('');setCode('');setQr('');setSecret('');setMessage('');return;}if(['SIGNED_IN','TOKEN_REFRESHED','USER_UPDATED','PASSWORD_RECOVERY'].includes(event)){active.current=false;run();}});
  return()=>{live=false;subscription.unsubscribe()};
 },[isAdmin]);
 async function verify(){if(!supabase||!factorId||code.length!==6)return;setBusy(true);let challengeIdToUse=challengeId;if(!challengeIdToUse){const {data,error}=await supabase.auth.mfa.challenge({factorId});if(error){setBusy(false);flash(error.message);return;}challengeIdToUse=data.id;}const {error}=await supabase.auth.mfa.verify({factorId,challengeId:challengeIdToUse,code});setBusy(false);if(error){flash(error.message);return;}active.current=false;setFactorId('');setChallengeId('');setCode('');setQr('');setSecret('');setMessage('');flash('Two-step verification successful.');}
 if(!factorId&&!message)return null;
 return <div className="modal-backdrop mfa-gate-backdrop"><section className="modal auth-modal mfa-gate" role="dialog" aria-modal="true" aria-labelledby="mfa-gate-title"><div className="modal-brand"><img className="brand-mark" src={`${import.meta.env.BASE_URL}fixit-logo.png`} alt="FixIt logo"/><b>FixIt account security</b></div><h2>{qr?'Set up administrator security':'Two-step verification'}</h2><p>{message||'Checking your account security…'}</p>{qr&&<div className="mfa-enrol"><img alt="Authenticator setup QR code" src={qr}/><label>Manual setup key<code className="mfa-secret">{secret}</code></label></div>}{factorId&&<form onSubmit={e=>{e.preventDefault();void verify()}}><label>6-digit authenticator code<input autoFocus inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={e=>setCode(e.target.value.replace(/\D/g,'').slice(0,6))} placeholder="000000"/></label><button className="btn btn-primary btn-full" disabled={busy||code.length!==6}>{busy?'Verifying…':qr?'Verify and secure account':'Verify and continue'}</button></form>}</section></div>;
}

export function MfaSecuritySettings({flash,isAdmin=false}:{flash:(message:string)=>void;isAdmin?:boolean}){
 const [factorId,setFactorId]=useState(''),[qr,setQr]=useState(''),[secret,setSecret]=useState(''),[code,setCode]=useState(''),[challengeId,setChallengeId]=useState(''),[busy,setBusy]=useState(false),[status,setStatus]=useState('Loading security settings…');
 async function refresh(){if(!supabase)return;const {data,error}=await supabase.auth.mfa.listFactors();if(error){setStatus(error.message);return;}const verified=data?.totp?.find(f=>f.status==='verified');setFactorId(verified?.id||'');setStatus(verified?'Authenticator 2FA is enabled for this account.':'Authenticator 2FA is not enabled.');}
 useEffect(()=>{void refresh();if(!supabase)return;const {data:{subscription}}=supabase.auth.onAuthStateChange(()=>{window.setTimeout(()=>void refresh(),0)});return()=>subscription.unsubscribe()},[]);
 async function enroll(){if(!supabase)return;setBusy(true);const {data,error}=await supabase.auth.mfa.enroll({factorType:'totp',friendlyName:'FixIt Authenticator'});setBusy(false);if(error){flash(error.message);return;}setFactorId(data.id);setQr(data.totp.qr_code);setSecret(data.totp.secret);setChallengeId('');setCode('');setStatus('Scan the QR code or enter the setup key, then verify a code to finish enabling 2FA.');}
 async function verifyEnrollment(){if(!supabase||!factorId||code.length!==6)return;setBusy(true);const {data:challenge,error:challengeError}=await supabase.auth.mfa.challenge({factorId});if(challengeError){setBusy(false);flash(challengeError.message);return;}const {error}=await supabase.auth.mfa.verify({factorId,challengeId:challenge.id,code});setBusy(false);if(error){flash(error.message);return;}setQr('');setSecret('');setCode('');setChallengeId('');flash('Authenticator 2FA is now enabled.');window.dispatchEvent(new Event('fixit-rewards-refresh'));await refresh();}
 async function requestDisable(){if(!supabase||!factorId)return;setBusy(true);const {data,error}=await supabase.auth.mfa.challenge({factorId});setBusy(false);if(error){flash(error.message);return;}setChallengeId(data.id);setCode('');setStatus('Enter a current authenticator code to confirm disabling 2FA.');}
 async function confirmDisable(){if(!supabase||!factorId||!challengeId||code.length!==6)return;setBusy(true);const {error:verifyError}=await supabase.auth.mfa.verify({factorId,challengeId,code});if(verifyError){setBusy(false);flash(verifyError.message);return;}const {error}=await supabase.auth.mfa.unenroll({factorId});setBusy(false);if(error){flash(error.message);return;}setQr('');setSecret('');setCode('');setChallengeId('');flash('Authenticator 2FA has been disabled.');await refresh();}
 return <div className="mfa-settings"><h4>Authenticator two-factor authentication (2FA)</h4><p>{isAdmin?'Administrator accounts must keep authenticator 2FA enabled. '+status:status}</p>{!factorId&&!qr&&<button className="btn btn-outline btn-small" disabled={busy} onClick={()=>void enroll()}>{busy?'Preparing…':'Enable authenticator 2FA'}</button>}{qr&&<div className="mfa-enrol"><p>1. Scan this QR code with Google Authenticator or another TOTP app. 2. Enter the six-digit code shown in the app.</p><img alt="Authenticator setup QR code" src={qr}/><label>Manual setup key<code className="mfa-secret">{secret}</code></label><label>6-digit authenticator code<input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={e=>setCode(e.target.value.replace(/\D/g,'').slice(0,6))}/></label><button className="btn btn-primary btn-small" disabled={busy||code.length!==6} onClick={()=>void verifyEnrollment()}>{busy?'Verifying…':'Verify and enable 2FA'}</button></div>}{factorId&&!qr&&<>{challengeId&&<><label>6-digit authenticator code<input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={e=>setCode(e.target.value.replace(/\D/g,'').slice(0,6))}/></label><button className="btn btn-outline btn-small" disabled={busy||code.length!==6} onClick={()=>void confirmDisable()}>{busy?'Verifying…':'Confirm and disable 2FA'}</button></>}{!isAdmin&&<button className="btn btn-outline btn-small danger-outline" disabled={busy||Boolean(challengeId)} onClick={()=>void requestDisable()}>Disable authenticator 2FA</button>}</>}</div>;
}
