import { useState } from 'react';
import { supabase } from '../lib/supabase';

const WORKER_URL = 'https://fixit-fix-ai.onwearinzepius.workers.dev';

export function FixAIReindexAdmin() {
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [manualTwoBusy, setManualTwoBusy] = useState(false);
  const [manualTwoMessage, setManualTwoMessage] = useState('');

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

  async function runManualTwoRefresh() {
    if (!supabase || manualTwoBusy) return;
    setManualTwoBusy(true);
    setManualTwoMessage('Checking administrator session…');

    try {
      const { data, error } = await supabase.auth.getSession();
      if (error) throw error;

      const token = data.session?.access_token;
      if (!token) throw new Error('Session expired. Sign in again.');

      setManualTwoMessage('Starting Manual 2 knowledge refresh…');

      const response = await fetch(WORKER_URL + '/admin/manual-two/refresh', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer ' + token,
          'Content-Type': 'application/json',
        },
        body: '{}',
      });

      const result = await response.json().catch(() => ({}));
      if (!response.ok) {
        throw new Error(result.error || 'Manual 2 refresh failed (HTTP ' + response.status + ').');
      }

      setManualTwoMessage(
        'Refresh accepted. Manual 2 is building its knowledge snapshot in the background. Verify completion in the snapshot records.'
      );
    } catch (error) {
      setManualTwoMessage(error instanceof Error ? error.message : 'Manual 2 refresh failed.');
    } finally {
      setManualTwoBusy(false);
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

      <hr />
      <h3>Manual 2 knowledge snapshot</h3>
      <p>Build or refresh the separate Manual 2 knowledge snapshot from published FixIt information. This does not reindex or modify Manual 1.</p>
      <button
        className="btn btn-primary btn-small"
        type="button"
        onClick={runManualTwoRefresh}
        disabled={manualTwoBusy || !supabase}
      >
        {manualTwoBusy ? 'Starting refresh…' : 'Refresh Manual 2 knowledge'}
      </button>
      {manualTwoMessage && <p className="muted" role="status" aria-live="polite">{manualTwoMessage}</p>}
    </section>
  );
}
