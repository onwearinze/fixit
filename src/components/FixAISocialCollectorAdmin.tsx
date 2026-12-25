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

      const session = sessionData.session;
      if (!session?.access_token) {
        throw new Error('Your admin session has expired. Please sign in again.');
      }

      const supabaseUrl = import.meta.env.VITE_SUPABASE_URL as string;
      const anonKey = import.meta.env.VITE_SUPABASE_ANON_KEY as string;

      if (!supabaseUrl || !anonKey) {
        throw new Error('Supabase connection configuration is missing.');
      }

      const controller = new AbortController();
      const timeout = window.setTimeout(() => controller.abort(), 180000);

      let response: Response;

      try {
        response = await fetch(
          `${supabaseUrl.replace(/\/$/, '')}/functions/v1/fix-ai-social-collector`,
          {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              apikey: anonKey,
              Authorization: `Bearer ${session.access_token}`,
            },
            body: JSON.stringify({}),
            signal: controller.signal,
          },
        );
      } finally {
        window.clearTimeout(timeout);
      }

      const responseText = await response.text();
      let data: CollectionResponse & { error?: string; message?: string };

      try {
        data = JSON.parse(responseText);
      } catch {
        throw new Error(
          `The collector returned an unreadable response (HTTP ${response.status}).`,
        );
      }

      if (!response.ok) {
        throw new Error(
          data.error || data.message ||
          `Social collection request failed (HTTP ${response.status}).`,
        );
      }

      if (!data || !Array.isArray(data.results)) {
        throw new Error('The collector returned an incomplete response.');
      }

      setResult(data);
    } catch (err) {
      if (err instanceof DOMException && err.name === 'AbortError') {
        setError(
          'The request exceeded three minutes. Check collection logs before retrying; the server may still have processed some sources.',
        );
      } else if (err instanceof TypeError) {
        setError(
          'Network request failed. Check your connection and the Edge Function status before retrying.',
        );
      } else {
        setError(
          err instanceof Error ? err.message : 'Social collection failed.',
        );
      }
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

      {busy && (
        <div className="form-note" role="status">
          Collection is running. This can take up to three minutes. Please
          keep this page open and do not start another collection.
        </div>
      )}

      {error && (
        <div className="form-note" role="alert">
          <strong>Collection request:</strong> {error}
        </div>
      )}

      {result && (
        <div className="social-collection-result" role="status">
          <div className="social-collection-heading">
            <strong>
              Collection {result.success ? 'completed successfully' : 'completed with errors'}
            </strong>
            <small>Completed: {new Date(result.completedAt).toLocaleString()}</small>
          </div>

          <div className="social-collection-summary">
            <div><span>Sources processed</span><strong>{result.processed}</strong></div>
            <div><span>Successful</span><strong>{result.successful}</strong></div>
            <div><span>No results</span><strong>{result.noResults}</strong></div>
            <div><span>Failed</span><strong>{result.failed}</strong></div>
            <div><span>Posts saved</span><strong>{result.collectedPosts}</strong></div>
            <div><span>Daily calls</span><strong>{result.dailyCallsRecorded} / {result.dailyLimit}</strong></div>
          </div>

          <div className="social-source-results">
            <h4>Source results</h4>
            <div className="social-source-table-wrap">
              <table className="social-source-table">
                <thead>
                  <tr>
                    <th scope="col">Source</th>
                    <th scope="col">Platform</th>
                    <th scope="col">Status</th>
                    <th scope="col">Posts</th>
                    <th scope="col">Details</th>
                  </tr>
                </thead>
                <tbody>
                  {result.results.map((item, index) => (
                    <tr key={`${item.source}-${item.platform}-${index}`}>
                      <td data-label="Source">{item.source}</td>
                      <td data-label="Platform">{item.platform}</td>
                      <td data-label="Status">
                        <span className={`social-status social-status-${item.status.toLowerCase().replace(/[^a-z0-9]+/g, '-')}`}>
                          {item.status}
                        </span>
                      </td>
                      <td data-label="Posts">{item.count}</td>
                      <td data-label="Details">{item.error || '—'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      )}
    </section>
  );
}
