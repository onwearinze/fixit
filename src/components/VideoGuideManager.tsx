import {useEffect,useRef,useState} from 'react';

import type {FormEvent,CSSProperties} from 'react';
import {supabase} from '../lib/supabase';


type VimeoPlayer={
 ready:()=>Promise<void>;
 on:(event:'timeupdate'|'seeked',callback:(event:any)=>void)=>void;
 off:(event:'timeupdate'|'seeked',callback:(event:any)=>void)=>void;
 destroy:()=>Promise<void>;
};
declare global { interface Window { Vimeo?: { Player: new (element:HTMLIFrameElement)=>VimeoPlayer } } }
let vimeoSdkPromise:Promise<void>|null=null;
function loadVimeoSdk():Promise<void>{
 if(window.Vimeo?.Player)return Promise.resolve();
 if(vimeoSdkPromise)return vimeoSdkPromise;
 vimeoSdkPromise=new Promise((resolve,reject)=>{
  const existing=document.querySelector<HTMLScriptElement>('script[data-fixit-vimeo-sdk]');
  if(existing){existing.addEventListener('load',()=>resolve(),{once:true});existing.addEventListener('error',()=>reject(new Error('Vimeo player SDK failed to load.')),{once:true});return;}
  const script=document.createElement('script');
  script.src='https://player.vimeo.com/api/player.js';
  script.async=true;
  script.dataset.fixitVimeoSdk='true';
  script.onload=()=>resolve();
  script.onerror=()=>reject(new Error('Vimeo player SDK failed to load.'));
  document.head.appendChild(script);
 });
 return vimeoSdkPromise;
}

type Guide={id:string;title:string;description:string|null;embed_url:string;sort_order:number;is_published:boolean;created_at:string};
const validVimeo=(value:string)=>/^https:\/\/(player\.)?vimeo\.com\/video\/[0-9]+(?:\?.*)?$/.test(value.trim());
export function VideoGuideManager({isAdmin,flash}:{isAdmin:boolean;flash:(message:string)=>void}){
 const [rows,setRows]=useState<Guide[]>([]),[title,setTitle]=useState(''),[description,setDescription]=useState(''),[url,setUrl]=useState(''),[busy,setBusy]=useState(false),[layout,setLayout]=useState('grid'),[columns,setColumns]=useState(2),[tileSize,setTileSize]=useState('medium');
 async function load(){if(!supabase)return;const {data,error}=await supabase.from('fixit_video_guides').select('*').order('sort_order').order('created_at');if(error){flash('Video guides could not be loaded: '+error.message);return}setRows((data||[]) as Guide[]);const {data:settings}=await supabase.from('fixit_video_settings').select('layout,columns,tile_size').eq('id',1).maybeSingle();if(settings){setLayout(settings.layout||'grid');setColumns(Number(settings.columns)||2);setTileSize(settings.tile_size||'medium')}}
 useEffect(()=>{void load()},[]);
 async function add(e:FormEvent){e.preventDefault();if(!supabase||!validVimeo(url)){flash('Paste a valid Vimeo player embed URL, such as https://player.vimeo.com/video/123456789.');return}setBusy(true);const {error}=await supabase.from('fixit_video_guides').insert({title:title.trim(),description:description.trim()||null,embed_url:url.trim(),sort_order:rows.length,is_published:true});setBusy(false);if(error){flash(error.message);return}setTitle('');setDescription('');setUrl('');flash('Video guide published.');await load()}
 async function update(id:string,patch:Partial<Guide>){if(!supabase)return;const {error}=await supabase.from('fixit_video_guides').update(patch).eq('id',id);if(error)flash(error.message);else await load()}
 async function remove(row:Guide){if(!supabase||!window.confirm(`Remove “${row.title}” from How it works? This will not delete the Vimeo video.`))return;const {error}=await supabase.from('fixit_video_guides').delete().eq('id',row.id);if(error)flash(error.message);else{flash('Video removed from FixIt.');await load()}}
 async function move(index:number,direction:-1|1){const target=index+direction;if(!supabase||target<0||target>=rows.length)return;const next=[...rows];[next[index],next[target]]=[next[target],next[index]];setRows(next);for(let i=0;i<next.length;i++){const {error}=await supabase.from('fixit_video_guides').update({sort_order:i}).eq('id',next[i].id);if(error){flash('Could not save video order: '+error.message);await load();return}}}
 async function saveLayout(){if(!supabase)return;setBusy(true);const {error}=await supabase.from('fixit_video_settings').upsert({id:1,layout,columns,tile_size:tileSize,updated_at:new Date().toISOString()},{onConflict:'id'});setBusy(false);flash(error?'Layout could not be saved: '+error.message:'How it works layout saved.');}
 if(!isAdmin)return null;
 return <section className="admin-list"><h3>How it works · Video guide manager</h3><p className="muted">Add Vimeo player embed links, publish or hide guides, arrange their order and control the public page layout. Changes appear on FixIt without a GitHub deployment.</p><form className="report-form" onSubmit={add}><label>Video title<input required maxLength={120} value={title} onChange={e=>setTitle(e.target.value)} placeholder="e.g. How to verify your locality"/></label><label>Description (optional)<textarea rows={2} maxLength={500} value={description} onChange={e=>setDescription(e.target.value)}/></label><label>Vimeo embed URL<input required type="url" value={url} onChange={e=>setUrl(e.target.value)} placeholder="https://player.vimeo.com/video/123456789"/></label><small className="muted">The Vimeo video must be publicly accessible or unlisted and allow embedding on fixit9ja.org. Viewers will not need Vimeo accounts.</small><button className="btn btn-primary" disabled={busy}>{busy?'Saving…':'Add and publish video'}</button></form><div className="form-grid"><label>Arrangement<select value={layout} onChange={e=>setLayout(e.target.value)}><option value="grid">Tiled grid</option><option value="featured">Featured + tiles</option><option value="list">Vertical list</option></select></label><label>Grid columns<select value={columns} onChange={e=>setColumns(Number(e.target.value))}><option value={1}>1 column</option><option value={2}>2 columns</option><option value={3}>3 columns</option></select></label><label>Tile size<select value={tileSize} onChange={e=>setTileSize(e.target.value)}><option value="small">Small</option><option value="medium">Medium</option><option value="large">Large</option></select></label></div><button className="btn btn-outline btn-small" onClick={()=>void saveLayout()} disabled={busy}>Save public layout</button><h4>Published and hidden videos</h4>{rows.map((row,index)=><article className="admin-row" key={row.id}><div><b>{row.title}</b><small>{row.description||'No description'}</small><small>{row.is_published?'Published':'Hidden'} · Position {index+1}</small><a href={row.embed_url} target="_blank" rel="noreferrer">Open Vimeo embed</a></div><div className="admin-actions"><button className="btn btn-outline btn-small" disabled={index===0} onClick={()=>void move(index,-1)}>↑</button><button className="btn btn-outline btn-small" disabled={index===rows.length-1} onClick={()=>void move(index,1)}>↓</button><button className="btn btn-outline btn-small" onClick={()=>void update(row.id,{is_published:!row.is_published})}>{row.is_published?'Hide':'Publish'}</button><button className="btn btn-outline btn-small danger-outline" onClick={()=>void remove(row)}>Remove</button></div></article>)}{!rows.length&&<p className="muted">No video guides have been added yet.</p>}</section>
}
export function HowItWorksPage({onShare,userId}:{onShare?:()=>void;userId?:string|null}){
 const [rows,setRows]=useState<Guide[]>([]);
 const [layout,setLayout]=useState<any>({layout:'grid',columns:2,tile_size:'medium'});
 const [loading,setLoading]=useState(true);
 const frameRefs=useRef<Record<string,HTMLIFrameElement|null>>({});
 useEffect(()=>{let live=true;(async()=>{if(!supabase){setLoading(false);return}const [{data},{data:setting}]=await Promise.all([supabase.from('fixit_video_guides').select('id,title,description,embed_url,sort_order,is_published,created_at').eq('is_published',true).order('sort_order').order('created_at'),supabase.from('fixit_video_settings').select('layout,columns,tile_size').eq('id',1).maybeSingle()]);if(!live)return;setRows((data||[]) as Guide[]);if(setting)setLayout({layout:setting.layout||'grid',columns:setting.columns||2,tile_size:setting.tile_size||'medium'});setLoading(false)})();return()=>{live=false}},[]);
 useEffect(()=>{
  if(!userId||!supabase||!rows.length)return;
  let disposed=false;
  const players:VimeoPlayer[]=[];
  const listeners:Array<{player:VimeoPlayer;time:(event:{seconds:number;duration:number})=>void;seek:(event:{seconds:number})=>void}>=[];
  void loadVimeoSdk().then(()=>{
  const Vimeo=window.Vimeo;
  if(disposed||!Vimeo?.Player)return;
  for(const row of rows){
   const iframe=frameRefs.current[row.id];
   if(!iframe)continue;
   const player=new Vimeo.Player(iframe);
   players.push(player);
   let sessionId:string|null=null;
   let watchedSeconds=0;
   let lastPosition:number|null=null;
   let lastSentSeconds=0;
   let durationSeconds=0;
   let completionReported=false;
   const onTime=async(event:{seconds:number;duration:number})=>{
    if(disposed||!supabase)return;
    if(Number.isFinite(event.duration)&&event.duration>0)durationSeconds=Math.ceil(event.duration);
    if(lastPosition!==null){
     const delta=event.seconds-lastPosition;
     if(delta>0&&delta<=2.5)watchedSeconds+=delta;
    }
    lastPosition=event.seconds;
    if(!sessionId||!durationSeconds)return;
    const reached=watchedSeconds>=durationSeconds*.8;
    if(watchedSeconds-lastSentSeconds<5&&!reached)return;
    lastSentSeconds=watchedSeconds;
    const {data,error}=await supabase.rpc('record_daily_civic_video_watch_progress',{
     p_session_id:sessionId,
     p_watched_seconds:Math.min(durationSeconds,Math.floor(watchedSeconds)),
     p_duration_seconds:durationSeconds
    });
    if(!disposed&&!error&&data?.completed&&!completionReported){
     completionReported=true;
     window.dispatchEvent(new Event('fixit-rewards-refresh'));
    }
   };
   const onSeek=(event:{seconds:number})=>{lastPosition=event.seconds;};
   player.on('timeupdate',onTime);
   player.on('seeked',onSeek);
   listeners.push({player,time:onTime,seek:onSeek});
   void player.ready().then(async()=>{
    if(disposed||!supabase)return;
    const {data,error}=await supabase.rpc('start_daily_civic_video_watch',{p_guide_id:row.id});
    if(error){console.warn('Daily video task tracking:',error.message);return;}
    sessionId=data?.session_id||null;
    watchedSeconds=Number(data?.watched_seconds)||0;
    lastSentSeconds=watchedSeconds;
    durationSeconds=Number(data?.duration_seconds)||0;
    if(data?.completed&&!completionReported){
     completionReported=true;
     window.dispatchEvent(new Event('fixit-rewards-refresh'));
    }
   }).catch(error=>console.warn('Vimeo player could not be initialised:',error));
  }
  }).catch(error=>console.warn('Vimeo player SDK could not be loaded:',error));
  return()=>{disposed=true;for(const item of listeners){item.player.off('timeupdate',item.time);item.player.off('seeked',item.seek)}for(const player of players){void player.destroy().catch(()=>undefined)}};
 },[rows,userId]);
 return <section className="how-it-works-page"><div className="page-heading"><span className="eyebrow">FIXIT LEARNING CENTRE</span><h1>How it works</h1><p>Short video guides to help you use FixIt 9ja confidently and participate in your community.</p>{onShare&&<div className="section-share-row"><button type="button" className="btn btn-outline btn-small section-share-button" onClick={onShare}>Share section</button></div>}</div>{loading?<p className="muted">Loading video guides…</p>:!rows.length?<div className="empty-state"><h3>Video guides are coming soon</h3><p>We are preparing helpful walkthroughs for reporting needs, locality verification and community participation.</p></div>:<div className={`howto-video-list howto-${layout.layout}`} style={{'--guide-columns':layout.columns||2} as CSSProperties}>{rows.map(row=><article className={`howto-video howto-${layout.tile_size||'medium'}`} key={row.id}><div className="howto-player"><iframe ref={element=>{frameRefs.current[row.id]=element}} src={row.embed_url} title={row.title} loading="lazy" allow="autoplay; fullscreen; picture-in-picture; clipboard-write; encrypted-media" allowFullScreen referrerPolicy="strict-origin-when-cross-origin"/></div><div className="howto-video-copy"><h3>{row.title}</h3>{row.description&&<p>{row.description}</p>}</div></article>)}</div>}</section>
}
