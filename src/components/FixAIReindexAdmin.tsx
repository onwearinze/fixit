import { useState } from 'react';
import { supabase } from '../lib/supabase';

const WORKER_URL = 'https://fixit-fix-ai.onwearinzepius.workers.dev';

export function FixAIReindexAdmin() {
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');

  async function runReindex() {
    if (!supabase || busy) return;
    setBusy(true);
    setMessage('Checking administrator session…');

    try {
      const { data, error } = await supabase.auth.getSession();
      if (error) throw error;

      const token = data.session?.access_token;
      if (!token) throw new Error('Session expired. Sign in again.');

      setMessage('Indexing Fix AI knowledge. Please keep this page open…');

      const response = await fetch(WORKER_URL + '/admin/reindex', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer ' + token,
          'Content-Type': 'application/json',
        },
        body: '{}',
      });

      const result = await response.json().catch(() => ({}));
      if (!response.ok) {
        throw new Error(result.error || 'Indexing failed (HTTP ' + response.status + ').');
      }

      setMessage('Success. ' + Number(result.indexedChunks || 0).toLocaleString() + ' knowledge chunks indexed.');
    } catch (error) {
      setMessage(error instanceof Error ? error.message : 'Fix AI indexing failed.');
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="profile-account-card" aria-label="Fix AI knowledge indexing">
      <h3>Fix AI knowledge</h3>
      <p>Refresh searchable knowledge from the FixIt manual, published website content and video guides.</p>
      <button className="btn btn-primary btn-small" type="button" onClick={runReindex} disabled={busy || !supabase}>
        {busy ? 'Indexing…' : 'Reindex Fix AI knowledge'}
      </button>
      {message && <p className="muted" role="status" aria-live="polite">{message}</p>}
    </section>
  );
}
