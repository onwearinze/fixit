-- FixIt democratic research and mock-election voting.
-- Ballots are private; public results expose aggregates only.

CREATE TABLE IF NOT EXISTS public.voting_polls (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 5 AND 140),
  description text NOT NULL DEFAULT '' CHECK (length(description) <= 3000),
  poll_type text NOT NULL CHECK (poll_type IN ('presidential_election', 'community_issue')),
  geographic_scope text NOT NULL CHECK (geographic_scope IN ('national', 'state', 'lga', 'community')),
  state text,
  lga text,
  community text,
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published', 'cancelled')),
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT voting_poll_dates_valid CHECK (ends_at > starts_at),
  CONSTRAINT voting_poll_scope_valid CHECK (
    (geographic_scope = 'national' AND state IS NULL AND lga IS NULL AND community IS NULL)
    OR (geographic_scope = 'state' AND state IS NOT NULL AND lga IS NULL AND community IS NULL)
    OR (geographic_scope = 'lga' AND state IS NOT NULL AND lga IS NOT NULL AND community IS NULL)
    OR (geographic_scope = 'community' AND state IS NOT NULL AND lga IS NOT NULL AND community IS NOT NULL)
  ),
  CONSTRAINT presidential_poll_must_be_national CHECK (
    poll_type <> 'presidential_election' OR geographic_scope = 'national'
  )
);

CREATE TABLE IF NOT EXISTS public.voting_candidates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  poll_id uuid NOT NULL REFERENCES public.voting_polls(id) ON DELETE CASCADE,
  candidate_name text NOT NULL CHECK (length(trim(candidate_name)) BETWEEN 2 AND 100),
  party_name text,
  ballot_number integer NOT NULL DEFAULT 1 CHECK (ballot_number > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (poll_id, ballot_number),
  UNIQUE (poll_id, candidate_name)
);

CREATE TABLE IF NOT EXISTS public.voting_ballots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  poll_id uuid NOT NULL REFERENCES public.voting_polls(id) ON DELETE CASCADE,
  candidate_id uuid NOT NULL REFERENCES public.voting_candidates(id) ON DELETE RESTRICT,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  gender_snapshot text,
  state_snapshot text NOT NULL,
  lga_snapshot text NOT NULL,
  community_snapshot text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT voting_ballot_gender_valid CHECK (gender_snapshot IS NULL OR gender_snapshot IN ('male','female','prefer_not_to_say')),
  CONSTRAINT voting_ballot_one_per_user UNIQUE (poll_id, user_id)
);

CREATE INDEX IF NOT EXISTS voting_polls_discovery_idx
  ON public.voting_polls(status, starts_at, ends_at);
CREATE INDEX IF NOT EXISTS voting_candidates_poll_idx
  ON public.voting_candidates(poll_id, ballot_number);
CREATE INDEX IF NOT EXISTS voting_ballots_poll_candidate_idx
  ON public.voting_ballots(poll_id, candidate_id);

ALTER TABLE public.voting_polls ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.voting_candidates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.voting_ballots ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "public read published voting polls" ON public.voting_polls;
CREATE POLICY "public read published voting polls"
  ON public.voting_polls FOR SELECT TO anon, authenticated
  USING (status = 'published');

DROP POLICY IF EXISTS "admins read all voting polls" ON public.voting_polls;
CREATE POLICY "admins read all voting polls"
  ON public.voting_polls FOR SELECT TO authenticated
  USING (public.is_admin());

DROP POLICY IF EXISTS "admins manage voting polls" ON public.voting_polls;
CREATE POLICY "admins manage voting polls"
  ON public.voting_polls FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "public read candidates for published polls" ON public.voting_candidates;
CREATE POLICY "public read candidates for published polls"
  ON public.voting_candidates FOR SELECT TO anon, authenticated
  USING (EXISTS (
    SELECT 1 FROM public.voting_polls p
    WHERE p.id = poll_id AND p.status = 'published'
  ));

DROP POLICY IF EXISTS "admins read all voting candidates" ON public.voting_candidates;
CREATE POLICY "admins read all voting candidates"
  ON public.voting_candidates FOR SELECT TO authenticated
  USING (public.is_admin());

DROP POLICY IF EXISTS "admins manage voting candidates" ON public.voting_candidates;
CREATE POLICY "admins manage voting candidates"
  ON public.voting_candidates FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

-- Ballot rows are never directly exposed to browser roles. All ballot access is via RPC.
REVOKE ALL ON TABLE public.voting_ballots FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.cast_poll_vote(p_poll_id uuid, p_candidate_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_profile public.profiles%ROWTYPE;
  v_poll public.voting_polls%ROWTYPE;
  v_gender text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in before voting.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = auth.uid()
  FOR SHARE;

  IF NOT FOUND OR NOT v_profile.locality_verified THEN
    RAISE EXCEPTION 'Only users with verified localities can vote.';
  END IF;

  SELECT gender INTO v_gender
  FROM public.profile_demographics
  WHERE user_id = auth.uid();

  SELECT * INTO v_poll
  FROM public.voting_polls
  WHERE id = p_poll_id AND status = 'published'
  FOR SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'This poll is not available.';
  END IF;

  IF now() < v_poll.starts_at THEN
    RAISE EXCEPTION 'Voting has not opened yet.';
  END IF;
  IF now() >= v_poll.ends_at THEN
    RAISE EXCEPTION 'Voting has closed.';
  END IF;

  IF v_poll.geographic_scope = 'state'
     AND lower(trim(v_profile.state)) <> lower(trim(v_poll.state)) THEN
    RAISE EXCEPTION 'This poll is restricted to verified residents of the selected state.';
  ELSIF v_poll.geographic_scope = 'lga'
     AND (lower(trim(v_profile.state)) <> lower(trim(v_poll.state))
       OR lower(trim(v_profile.lga)) <> lower(trim(v_poll.lga))) THEN
    RAISE EXCEPTION 'This poll is restricted to verified residents of the selected LGA.';
  ELSIF v_poll.geographic_scope = 'community'
     AND (lower(trim(v_profile.state)) <> lower(trim(v_poll.state))
       OR lower(trim(v_profile.lga)) <> lower(trim(v_poll.lga))
       OR lower(trim(v_profile.community)) <> lower(trim(v_poll.community))) THEN
    RAISE EXCEPTION 'This poll is restricted to verified residents of the selected community.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.voting_candidates c
    WHERE c.id = p_candidate_id AND c.poll_id = p_poll_id
  ) THEN
    RAISE EXCEPTION 'Select a valid candidate or option for this poll.';
  END IF;

  INSERT INTO public.voting_ballots(
    poll_id, candidate_id, user_id, gender_snapshot,
    state_snapshot, lga_snapshot, community_snapshot
  ) VALUES (
    p_poll_id, p_candidate_id, auth.uid(), v_gender,
    v_profile.state, v_profile.lga, v_profile.community
  );

  RETURN jsonb_build_object('success', true, 'message', 'Your vote has been recorded. You cannot vote again in this poll.');
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'You have already voted in this poll. Each verified account may cast one ballot.';
END;
$$;


CREATE OR REPLACE FUNCTION public.has_voted_in_poll(p_poll_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.voting_ballots
    WHERE poll_id = p_poll_id AND user_id = auth.uid()
  );
$$;

REVOKE ALL ON FUNCTION public.has_voted_in_poll(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_voted_in_poll(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_poll_results(p_poll_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_poll public.voting_polls%ROWTYPE;
  v_results jsonb;
BEGIN
  SELECT * INTO v_poll
  FROM public.voting_polls
  WHERE id = p_poll_id AND status = 'published';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Poll not found.';
  END IF;

  IF now() < v_poll.ends_at AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'Aggregated results will be available after voting closes.';
  END IF;

  SELECT jsonb_build_object(
    'total_votes', (SELECT count(*) FROM public.voting_ballots b WHERE b.poll_id = p_poll_id),
    'candidates', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'candidate_id', c.id,
        'candidate_name', c.candidate_name,
        'party_name', c.party_name,
        'votes', (SELECT count(*) FROM public.voting_ballots b WHERE b.poll_id = p_poll_id AND b.candidate_id = c.id),
        'gender', COALESCE((
          SELECT jsonb_object_agg(g.gender_label, g.vote_count)
          FROM (
            SELECT CASE gender_snapshot
              WHEN 'male' THEN 'Male'
              WHEN 'female' THEN 'Female'
              ELSE 'Prefer not to say / Not provided'
            END AS gender_label, count(*) AS vote_count
            FROM public.voting_ballots b
            WHERE b.poll_id = p_poll_id AND b.candidate_id = c.id
            GROUP BY 1
            HAVING count(*) >= 5
          ) g
        ), '{}'::jsonb),
        'states', COALESCE((
          SELECT jsonb_object_agg(s.state_name, s.vote_count)
          FROM (
            SELECT state_snapshot AS state_name, count(*) AS vote_count
            FROM public.voting_ballots b
            WHERE b.poll_id = p_poll_id AND b.candidate_id = c.id
            GROUP BY state_snapshot
            HAVING count(*) >= 5
          ) s
        ), '{}'::jsonb),
        'lgas', COALESCE((
          SELECT jsonb_object_agg(l.lga_name, l.vote_count)
          FROM (
            SELECT lga_snapshot AS lga_name, count(*) AS vote_count
            FROM public.voting_ballots b
            WHERE b.poll_id = p_poll_id AND b.candidate_id = c.id
            GROUP BY lga_snapshot
            HAVING count(*) >= 5
          ) l
        ), '{}'::jsonb)
      ) ORDER BY c.ballot_number)
      FROM public.voting_candidates c WHERE c.poll_id = p_poll_id
    ), '[]'::jsonb)
  ) INTO v_results;

  RETURN v_results;
END;
$$;

REVOKE ALL ON FUNCTION public.cast_poll_vote(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cast_poll_vote(uuid, uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_poll_results(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_poll_results(uuid) TO anon, authenticated;
