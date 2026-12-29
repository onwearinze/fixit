import { useEffect, useMemo, useRef, useState } from 'react';
import type { FormEvent, PointerEvent } from 'react';
import { X, Send, Minus, Settings2, Trash2 } from 'lucide-react';
import { supabase } from '../lib/supabase';
import ReactMarkdown from 'react-markdown';
import remarkGfm from 'remark-gfm';

type ChatMessage = { id: string; role: 'user' | 'assistant'; content: string; created_at?: string };
type Conversation = { id: string; title: string; updated_at: string };

const WORKER_URL = (import.meta.env.VITE_FIX_AI_WORKER_URL || '').trim();

export function FixAssistant({ userId }: { userId: string | null }) {
  const [sessionReady, setSessionReady] = useState(false);
  const [visible, setVisible] = useState(false);
  const [minimized, setMinimized] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [input, setInput] = useState('');
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [conversation, setConversation] = useState<Conversation | null>(null);
  const [historyEnabled, setHistoryEnabled] = useState(false);
  const [memoryEnabled, setMemoryEnabled] = useState(false);
  const [personalMemory, setPersonalMemory] = useState('');
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [savingSettings, setSavingSettings] = useState(false);
  const [position, setPosition] = useState<{ x: number; y: number }>(() => {
    try { const v = JSON.parse(localStorage.getItem('fix-ai-position') || 'null'); if (v && Number.isFinite(v.x) && Number.isFinite(v.y)) return v; } catch {}
    return { x: Math.max(16, window.innerWidth - 78), y: Math.max(16, window.innerHeight - 92) };
  });
  const drag = useRef<{ pointerId: number; startX: number; startY: number; x: number; y: number } | null>(null);
  const didDrag = useRef(false);
  const endRef = useRef<HTMLDivElement>(null);
  const canUse = Boolean(userId && supabase && WORKER_URL);
  const orderedMessages = useMemo(() => messages, [messages]);

  useEffect(() => {
    let alive = true;
    if (!userId || !supabase) { setSessionReady(false); setVisible(false); return; }
    supabase.auth.getSession().then(({ data }) => {
      if (alive) setSessionReady(Boolean(data.session?.user?.id === userId));
    });
    const { data: listener } = supabase.auth.onAuthStateChange((_event, session) => {
      if (!alive) return;
      const ok = Boolean(session?.user?.id === userId);
      setSessionReady(ok);
      if (!ok) { setVisible(false); setMessages([]); setConversation(null); }
    });
    return () => { alive = false; listener.subscription.unsubscribe(); };
  }, [userId]);

  useEffect(() => {
    if (!sessionReady || !userId || !supabase) return;
    let alive = true;
    (async () => {
      const { data, error: settingsError } = await supabase.from('fix_ai_user_settings')
        .select('history_enabled,memory_enabled,personal_memory').eq('user_id', userId).maybeSingle();
      if (!alive) return;
      if (settingsError && settingsError.code !== 'PGRST116') { setError('Fix settings could not be loaded.'); return; }
      if (data) {
        setHistoryEnabled(data.history_enabled === true);
        setMemoryEnabled(data.memory_enabled === true);
        setPersonalMemory(data.personal_memory || '');
      } else {
        const { error: insertError } = await supabase.from('fix_ai_user_settings').insert({ user_id: userId });
        if (insertError && insertError.code !== '23505') console.warn('Fix settings:', insertError.message);
      }
      if (data?.history_enabled === true) {
        const { data: rows } = await supabase.from('fix_ai_conversations').select('id,title,updated_at')
          .eq('user_id', userId).order('updated_at', { ascending: false }).limit(1);
        if (alive && rows?.[0]) {
          setConversation(rows[0] as Conversation);
          const { data: history } = await supabase.from('fix_ai_messages').select('id,role,content,created_at')
            .eq('conversation_id', rows[0].id).order('created_at', { ascending: true }).limit(40);
          if (alive) setMessages((history || []) as ChatMessage[]);
        }
      }
    })();
    return () => { alive = false; };
  }, [sessionReady, userId]);

  useEffect(() => { endRef.current?.scrollIntoView({ behavior: 'smooth' }); }, [messages, visible, minimized]);

  function safeAreaInsets() {
    const styles = getComputedStyle(document.documentElement);
    const read = (name: string) =>
      parseFloat(styles.getPropertyValue(name)) || 0;

    return {
      top: read('--fix-ai-safe-top'),
      right: read('--fix-ai-safe-right'),
      bottom: read('--fix-ai-safe-bottom'),
      left: read('--fix-ai-safe-left'),
    };
  }

  function clamp(x: number, y: number) {
    const size = 58;
    const gap = 12;
    const safe = safeAreaInsets();

    const minX = safe.left + gap;
    const minY = safe.top + gap;
    const maxX = Math.max(
      minX,
      window.innerWidth - size - safe.right - gap
    );
    const maxY = Math.max(
      minY,
      window.innerHeight - size - safe.bottom - gap
    );

    return {
      x: Math.min(Math.max(minX, x), maxX),
      y: Math.min(Math.max(minY, y), maxY),
    };
  }

  useEffect(() => {
    const reposition = () => {
      setPosition(p => clamp(p.x, p.y));
    };

    reposition();
    window.addEventListener('resize', reposition);
    window.addEventListener('orientationchange', reposition);
    window.visualViewport?.addEventListener('resize', reposition);

    return () => {
      window.removeEventListener('resize', reposition);
      window.removeEventListener('orientationchange', reposition);
      window.visualViewport?.removeEventListener('resize', reposition);
    };
  }, []);
  function onPointerDown(e: PointerEvent<HTMLButtonElement>) {
    if ((e.target as HTMLElement).closest('[data-no-drag]')) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    didDrag.current = false;
    drag.current = { pointerId: e.pointerId, startX: e.clientX, startY: e.clientY, x: position.x, y: position.y };
  }
  function onPointerMove(e: PointerEvent<HTMLButtonElement>) {
    const d = drag.current; if (!d || d.pointerId !== e.pointerId) return;
    if (Math.abs(e.clientX - d.startX) + Math.abs(e.clientY - d.startY) > 6) didDrag.current = true;
    const p = clamp(d.x + e.clientX - d.startX, d.y + e.clientY - d.startY);
    setPosition(p);
  }
  function onPointerUp(e: PointerEvent<HTMLButtonElement>) {
    if (!drag.current || drag.current.pointerId !== e.pointerId) return;
    drag.current = null;
    setPosition(p => { const c = clamp(p.x, p.y); localStorage.setItem('fix-ai-position', JSON.stringify(c)); return c; });
  }

  useEffect(() => {
    const open = () => { setVisible(true); setMinimized(false); };
    window.addEventListener('fixit-open-fix-assistant', open);
    return () => window.removeEventListener('fixit-open-fix-assistant', open);
  }, []);

  async function saveSettings() {
    if (!supabase || !userId) return;
    setSavingSettings(true); setError('');
    const { error: saveError } = await supabase.from('fix_ai_user_settings').upsert({
      user_id: userId, history_enabled: historyEnabled, memory_enabled: memoryEnabled,
      personal_memory: memoryEnabled ? personalMemory.slice(0, 2000) : ''
    }, { onConflict: 'user_id' });
    if (saveError) {
      setError('Could not save your privacy settings: ' + saveError.message);
    } else {
      setError('');
      if (!historyEnabled) {
        setMessages([]);
        setConversation(null);
      }
      if (!memoryEnabled) setPersonalMemory('');
    }
    setSavingSettings(false);
  }

  async function startConversation() {
    if (!supabase || !userId) return null;
    if (conversation) return conversation.id;
    const { data, error: createError } = await supabase.from('fix_ai_conversations')
      .insert({ user_id: userId, title: 'New conversation' }).select('id,title,updated_at').single();
    if (createError || !data) throw new Error(createError?.message || 'Could not start a conversation.');
    setConversation(data as Conversation);
    return data.id as string;
  }

  async function sendMessage(e: FormEvent) {
    e.preventDefault();
    const prompt = input.trim();
    if (!prompt || busy || !canUse || !supabase) return;
    setBusy(true); setError(''); setInput('');
    const optimistic: ChatMessage = { id: crypto.randomUUID(), role: 'user', content: prompt };
    const prior = messages.slice(-12).map(m => ({ role: m.role, content: m.content }));
    setMessages(old => [...old, optimistic]);
    try {
      const { data: sessionData } = await supabase.auth.getSession();
      const accessToken = sessionData.session?.access_token;
      if (!accessToken || sessionData.session?.user?.id !== userId) throw new Error('Please sign in again to use Fix.');
      let conversationId: string | null = null;
      if (historyEnabled) {
        conversationId = await startConversation();
        const { error: saveUserError } = await supabase.from('fix_ai_messages').insert({
          conversation_id: conversationId, user_id: userId, role: 'user', content: prompt
        });
        if (saveUserError) throw new Error('Your message could not be saved: ' + saveUserError.message);
      }
      const response = await fetch(WORKER_URL, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${accessToken}` },
        body: JSON.stringify({
          message: prompt,
          conversationId,
          history: historyEnabled ? undefined : prior.slice(-8),
        })
      });
      const payload = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(payload.error || `Fix could not respond (${response.status}).`);
      const answer = String(payload.reply || '').trim();
      if (!answer) throw new Error('Fix returned an empty response. Please try again.');
      window.dispatchEvent(new CustomEvent('fixit-fix-question-answered', { detail: { question: prompt } }));
      const reply: ChatMessage = { id: crypto.randomUUID(), role: 'assistant', content: answer };
      setMessages(old => [...old, reply]);
      if (historyEnabled && conversationId) {
        const { error: saveAssistantError } = await supabase.from('fix_ai_messages').insert({
          conversation_id: conversationId, user_id: userId, role: 'assistant', content: answer
        });
        if (saveAssistantError) setError('Reply received, but could not be saved to your history.');
        await supabase.from('fix_ai_conversations').update({ updated_at: new Date().toISOString() }).eq('id', conversationId);
      }
    } catch (err) {
      setMessages(old => old.filter(m => m.id !== optimistic.id));
      setInput(prompt);
      setError(err instanceof Error ? err.message : 'Fix is temporarily unavailable.');
    } finally { setBusy(false); }
  }

  async function clearHistory() {
    if (!supabase || !userId || !window.confirm('Delete your Fix conversation history? This cannot be undone.')) return;
    const { error: deleteError } = await supabase.from('fix_ai_conversations').delete().eq('user_id', userId);
    if (deleteError) setError('History could not be deleted: ' + deleteError.message);
    else { setMessages([]); setConversation(null); setError(''); }
  }

  if (!canUse || !sessionReady) return null;

  return <div className="fix-ai-root" data-side={position.x < window.innerWidth / 2 ? 'left' : 'right'} style={{ left: position.x, top: position.y }}>
    {visible && !minimized && <section className="fix-ai-panel" aria-label="Chat with Fix">
      <header className="fix-ai-header">
        <div className="fix-ai-brand">
          <img src="/fix-ai-logo.png" alt="FixIt logo" />
          <span><strong>Fix</strong><small>FixIt 9ja assistant</small></span>
        </div>
        <div className="fix-ai-header-actions">
          <button type="button" aria-label="Privacy settings" onClick={() => setSettingsOpen(v => !v)}><Settings2 size={17}/></button>
          <button type="button" aria-label="Minimise Fix" onClick={() => setMinimized(true)}><Minus size={17}/></button>
          <button type="button" aria-label="Close Fix" onClick={() => setVisible(false)}><X size={17}/></button>
        </div>
      </header>
      {settingsOpen ? <div className="fix-ai-settings">
        <h3>Privacy and memory</h3>
        <label><input type="checkbox" checked={historyEnabled} onChange={e => setHistoryEnabled(e.target.checked)}/> Save my Fix conversation history</label>
        <label><input type="checkbox" checked={memoryEnabled} onChange={e => setMemoryEnabled(e.target.checked)}/> Use my private personal memory</label>
        <p>Your memory is private to your account. It is not shared with other users or used to train a shared model.</p>
        <label className="fix-ai-memory-label">Private notes for Fix<textarea value={personalMemory} maxLength={2000} rows={4} disabled={!memoryEnabled} onChange={e => setPersonalMemory(e.target.value)} placeholder="Add information you want Fix to remember for your future chats."/></label>
        <div className="fix-ai-settings-actions"><button type="button" onClick={() => void saveSettings()} disabled={savingSettings}>{savingSettings ? 'Saving…' : 'Save settings'}</button><button type="button" className="danger" onClick={() => void clearHistory()}><Trash2 size={14}/> Delete history</button></div>
      </div> : <>
        <div className="fix-ai-messages">
          {!messages.length && <div className="fix-ai-welcome"><b>Hello. I’m Fix.</b><p>I can help you understand FixIt, participate responsibly and navigate community reporting, verification, rewards and other platform features.</p></div>}
          {orderedMessages.map(m => <article key={m.id} className={`fix-ai-message ${m.role}`}>
            <span>{m.role === 'user' ? 'You' : 'Fix'}</span>
            {m.role === 'assistant' ? (
              <div className="fix-ai-markdown">
                <ReactMarkdown remarkPlugins={[remarkGfm]}>{m.content}</ReactMarkdown>
              </div>
            ) : <p>{m.content}</p>}
          </article>)}
          {busy && <div className="fix-ai-typing">Fix is thinking…</div>}
          <div ref={endRef}/>
        </div>
        {error && <p className="fix-ai-error" role="alert">{error}</p>}
        <form className="fix-ai-composer" onSubmit={sendMessage}>
          <textarea value={input} onChange={e => setInput(e.target.value)} placeholder="Ask Fix…" rows={2} maxLength={4000} disabled={busy}/>
          <button type="submit" aria-label="Send message" disabled={busy || !input.trim()}><Send size={17}/></button>
        </form>
      </>}
    </section>}
    <button type="button" className="fix-ai-launcher" aria-label={visible && !minimized ? 'Fix chat open' : 'Open Fix assistant'}
      onPointerDown={onPointerDown} onPointerMove={onPointerMove} onPointerUp={onPointerUp} onPointerCancel={onPointerUp}
      onClick={() => { if (didDrag.current) { didDrag.current = false; return; } setVisible(true); setMinimized(false); }}>
      <img src="/fix-ai-logo.png" alt="FixIt logo" />
    </button>
  </div>;
}
