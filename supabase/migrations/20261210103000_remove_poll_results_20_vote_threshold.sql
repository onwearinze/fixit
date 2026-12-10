-- Remove the 20-ballot threshold.
-- Only administrators and participants who have voted can see results.
-- Small demographic/geographic groups remain suppressed below five ballots.

CREATE OR REPLACE FUNCTION public.get_poll_results(p_poll_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $fn$
DECLARE
  v_poll public.voting_polls%ROWTYPE;
  v_results jsonb;
  v_total bigint;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in to view poll results.';
  END IF;

  SELECT * INTO v_poll
  FROM public.voting_polls
  WHERE id = p_poll_id AND status = 'published';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Poll not found.';
  END IF;

  SELECT count(*) INTO v_total
  FROM public.voting_ballots
  WHERE poll_id = p_poll_id;

  IF NOT public.is_admin()
     AND NOT public.has_voted_in_poll(p_poll_id) THEN
    RAISE EXCEPTION 'Cast your ballot before viewing results.';
  END IF;

  SELECT jsonb_build_object(
    'total_votes', v_total,
    'candidates', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'candidate_id', c.id,
        'candidate_name', c.candidate_name,
        'party_name', c.party_name,
        'votes', (
          SELECT count(*)
          FROM public.voting_ballots b
          WHERE b.poll_id = p_poll_id
            AND b.candidate_id = c.id
        ),
        'gender', COALESCE((
          SELECT jsonb_object_agg(g.gender_label, g.vote_count)
          FROM (
            SELECT CASE gender_snapshot
              WHEN 'male' THEN 'Male'
              WHEN 'female' THEN 'Female'
              ELSE 'Prefer not to say / Not provided'
            END AS gender_label,
            count(*) AS vote_count
            FROM public.voting_ballots b
            WHERE b.poll_id = p_poll_id
              AND b.candidate_id = c.id
            GROUP BY 1
            HAVING count(*) >= 5
          ) g
        ), '{}'::jsonb),
        'states', COALESCE((
          SELECT jsonb_object_agg(s.state_name, s.vote_count)
          FROM (
            SELECT state_snapshot AS state_name,
              count(*) AS vote_count
            FROM public.voting_ballots b
            WHERE b.poll_id = p_poll_id
              AND b.candidate_id = c.id
            GROUP BY state_snapshot
            HAVING count(*) >= 5
          ) s
        ), '{}'::jsonb),
        'lgas', COALESCE((
          SELECT jsonb_object_agg(l.lga_name, l.vote_count)
          FROM (
            SELECT lga_snapshot AS lga_name,
              count(*) AS vote_count
            FROM public.voting_ballots b
            WHERE b.poll_id = p_poll_id
              AND b.candidate_id = c.id
            GROUP BY lga_snapshot
            HAVING count(*) >= 5
          ) l
        ), '{}'::jsonb)
      ) ORDER BY c.ballot_number)
      FROM public.voting_candidates c
      WHERE c.poll_id = p_poll_id
    ), '[]'::jsonb)
  ) INTO v_results;

  RETURN v_results;
END;
$fn$;

REVOKE ALL ON FUNCTION public.get_poll_results(uuid)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.get_poll_results(uuid)
TO authenticated;
