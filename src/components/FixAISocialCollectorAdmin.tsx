import { useState } from 'react';
import { supabase } from '../lib/supabase';

type Result = {
  source: string;
  platform: string;
  status: string;
  count: number;
  error?: string;
};

type CollectionResponse = {
  success: boolean;
  processed: number;
  successful: number;
  noResults: number;
  failed: number;
  collectedPosts: number;
  dailyCallsRecorded: number;
  dailyLimit: number;
  results: Result[];
  completedAt: string;
  message?: string;
  error?: string;
};

export function FixAISocialCollectorAdmin() {
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<CollectionResponse | null>(null);
  const [error, setError] = useState('');

  async function collect() {
    if (!supabase || busy) return;

    setBusy(true);
    setError('');
    setResult(null);

    try {
      const { data: sessionData, error: sessionError } =
        await supabase.auth.getSession();

      if (sessionError) throw sessionError;
      if (!sessionData.session) {
        throw new Error('Your admin session has expired. Please sign in again.');
      }

      const { data, error: invokeError } =
        await supabase.functions.invoke('fix-ai-social-collector', {
          body: {},
        });

      if (invokeError) throw invokeError;
      if (!data) throw new Error('The collector returned an empty response.');
      if (data.error && !data.results) {
        throw new Error(data.error);
      }

      setResult(data as CollectionResponse);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Social collection failed.');
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="admin-list">
      <h3>Fix AI · Social intelligence</h3>
      <p className="muted">
        Collect recent public material from the approved YouTube, TikTok and
        Reddit sources. Collected material is stored separately from the
        authoritative Fix AI knowledge index.
      </p>

      <div className="admin-actions">
        <button className="btn btn-outline" onClick={collect} disabled={busy}>
          {busy ? 'Collecting social updates…' : 'Run social collection'}
        </button>
      </div>

      {error && <div className="form-note"><span>{error}</span></div>}

      {result && (
        <div className="form-note">
          <strong>Collection {result.success ? 'completed' : 'completed with errors'}</strong>
          <p>
            Sources processed: {result.processed} · Successful: {result.successful}
            {' '}· No results: {result.noResults} · Failed: {result.failed}
          </p>
          <p>
            Posts saved: {result.collectedPosts} · Daily calls recorded:{' '}
            {result.dailyCallsRecorded}/{result.dailyLimit}
          </p>
          {result.results?.map((item, index) => (
            <p key={`${item.source}-${index}`}>
              <strong>{item.source}</strong> ({item.platform}): {item.status}
              {' '}· {item.count} posts
              {item.error ? ` · ${item.error}` : ''}
            </p>
          ))}
          <small>
            Completed: {new Date(result.completedAt).toLocaleString()}
          </small>
        </div>
      )}
    </section>
  );
}
