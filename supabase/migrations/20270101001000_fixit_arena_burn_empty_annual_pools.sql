-- FixIt Arena annual settlement:
-- Preserve administrator exclusion.
-- Burn empty pools independently instead of aborting all pool settlements.
-- Keep a permanent audit record of every burned pool.

BEGIN;

-- Add an explicit burned state to annual reward pools.
ALTER TABLE public.arena_reward_pools
  DROP CONSTRAINT IF EXISTS arena_reward_pools_status_check;

ALTER TABLE public.arena_reward_pools
  ADD CONSTRAINT arena_reward_pools_status_check
  CHECK (status IN ('open', 'settled', 'burned'));

-- Permanent audit trail for undistributed annual reward pools.
CREATE TABLE IF NOT EXISTS public.arena_reward_pool_burns (
  pool_year integer NOT NULL,
  pool_scope text NOT NULL
    CHECK (pool_scope IN ('national', 'state')),
  state_name text NOT NULL DEFAULT '',
  burned_amount numeric(14,2) NOT NULL
    CHECK (burned_amount >= 0),
  reason text NOT NULL,
  burned_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (pool_year, pool_scope, state_name),
  CHECK (
    (pool_scope = 'national' AND state_name = '')
    OR
    (pool_scope = 'state' AND state_name <> '')
  )
);

ALTER TABLE public.arena_reward_pool_burns ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.arena_reward_pool_burns
FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.arena_settle_annual_pools(p_year integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  pool_row record;
  pool_cents bigint;
  weight_sum numeric;
  remainder_cents bigint;
  paid numeric(14,2);
  payout_row record;
  total_paid numeric(14,2) := 0;
  total_burned numeric(14,2) := 0;
  burned_count integer := 0;
  settled_count integer := 0;
BEGIN
  FOR pool_row IN
    SELECT *
    FROM public.arena_reward_pools
    WHERE pool_year = p_year
      AND status = 'open'
    ORDER BY pool_scope, state_name
    FOR UPDATE
  LOOP
    pool_cents := round(pool_row.amount * 100)::bigint;

    CREATE TEMPORARY TABLE IF NOT EXISTS arena_annual_rank_work (
      user_id uuid,
      rank_no integer,
      score bigint,
      elapsed bigint,
      weight numeric,
      base_cents bigint
    ) ON COMMIT DROP;

    TRUNCATE TABLE arena_annual_rank_work;

    -- National pool: completed annual Daily Challenge attempts.
    -- Administrators are explicitly excluded.
    IF pool_row.pool_scope = 'national' THEN

      INSERT INTO arena_annual_rank_work(
        user_id, rank_no, score, elapsed
      )
      SELECT
        user_id,
        row_number() OVER (
          ORDER BY score DESC, elapsed ASC, user_id
        ),
        score,
        elapsed
      FROM (
        SELECT
          a.user_id,
          sum(a.score)::bigint AS score,
          sum(coalesce(a.elapsed_seconds, 0))::bigint AS elapsed
        FROM public.arena_daily_attempts a
        JOIN public.profiles p ON p.id = a.user_id
        WHERE a.status = 'completed'
          AND extract(year FROM a.day_key) = p_year
          AND p.role <> 'admin'::public.fixit_role
        GROUP BY a.user_id
      ) q
      ORDER BY score DESC, elapsed ASC, user_id
      LIMIT 25;

    ELSE

      -- State pool: only contributions belonging to this exact state.
      -- Administrators are explicitly excluded.
      INSERT INTO arena_annual_rank_work(
        user_id, rank_no, score, elapsed
      )
      SELECT
        user_id,
        row_number() OVER (
          ORDER BY score DESC, elapsed ASC, user_id
        ),
        score,
        elapsed
      FROM (
        SELECT
          c.user_id,
          sum(a.score)::bigint AS score,
          sum(coalesce(a.elapsed_seconds, 0))::bigint AS elapsed
        FROM public.arena_reward_pool_contributions c
        JOIN public.arena_daily_attempts a
          ON a.session_id = c.session_id
         AND a.user_id = c.user_id
        JOIN public.profiles p ON p.id = c.user_id
        WHERE c.state_name = pool_row.state_name
          AND extract(year FROM c.day_key) = p_year
          AND a.status = 'completed'
          AND p.role <> 'admin'::public.fixit_role
        GROUP BY c.user_id
      ) q
      ORDER BY score DESC, elapsed ASC, user_id
      LIMIT 25;

    END IF;

    SELECT count(*)
    INTO weight_sum
    FROM arena_annual_rank_work;

    -- No eligible winner: burn this pool only, then continue
    -- processing the remaining national/state pools.
    IF weight_sum = 0 THEN

      INSERT INTO public.arena_reward_pool_burns (
        pool_year,
        pool_scope,
        state_name,
        burned_amount,
        reason
      )
      VALUES (
        p_year,
        pool_row.pool_scope,
        pool_row.state_name,
        pool_row.amount,
        'No eligible non-administrator winners'
      )
      ON CONFLICT (pool_year, pool_scope, state_name)
      DO NOTHING;

      UPDATE public.arena_reward_pools
      SET
        distributed_amount = 0,
        status = 'burned',
        settled_at = clock_timestamp()
      WHERE pool_year = p_year
        AND pool_scope = pool_row.pool_scope
        AND state_name = pool_row.state_name
        AND status = 'open';

      total_burned := total_burned + pool_row.amount;
      burned_count := burned_count + 1;

      CONTINUE;
    END IF;

    -- Existing reward weighting is preserved.
    UPDATE arena_annual_rank_work
    SET weight = CASE rank_no
      WHEN 1 THEN 10::numeric
      WHEN 2 THEN 8::numeric
      WHEN 3 THEN 6::numeric
      ELSE 76::numeric / 22
    END;

    SELECT sum(weight)
    INTO weight_sum
    FROM arena_annual_rank_work;

    UPDATE arena_annual_rank_work
    SET base_cents =
      floor(pool_cents * weight / weight_sum)::bigint;

    SELECT
      pool_cents - coalesce(sum(base_cents), 0)
    INTO remainder_cents
    FROM arena_annual_rank_work;

    -- Deterministic largest-remainder cent allocation.
    WITH ordered AS (
      SELECT
        user_id,
        rank_no,
        row_number() OVER (
          ORDER BY
            (
              pool_cents * weight / weight_sum
              - floor(pool_cents * weight / weight_sum)
            ) DESC,
            rank_no
        ) AS cent_order
      FROM arena_annual_rank_work
    )
    UPDATE arena_annual_rank_work w
    SET base_cents = w.base_cents
      + CASE
          WHEN o.cent_order <= remainder_cents THEN 1
          ELSE 0
        END
    FROM ordered o
    WHERE o.user_id = w.user_id;

    FOR payout_row IN
      SELECT *
      FROM arena_annual_rank_work
      ORDER BY rank_no
    LOOP

      INSERT INTO public.arena_annual_payouts (
        pool_year,
        pool_scope,
        state_name,
        user_id,
        rank,
        percentage,
        amount
      )
      VALUES (
        p_year,
        pool_row.pool_scope,
        pool_row.state_name,
        payout_row.user_id,
        payout_row.rank_no,
        payout_row.weight / weight_sum,
        payout_row.base_cents / 100.0
      )
      ON CONFLICT (
        pool_year, pool_scope, state_name, user_id
      )
      DO UPDATE SET
        rank = excluded.rank,
        percentage = excluded.percentage,
        amount = excluded.amount;

      INSERT INTO public.community_points_ledger (
        user_id,
        points,
        event_type,
        idempotency_key,
        details
      )
      VALUES (
        payout_row.user_id,
        payout_row.base_cents / 100.0,
        'arena_annual_payout',
        'arena-annual-payout:' ||
          p_year::text || ':' ||
          pool_row.pool_scope || ':' ||
          coalesce(nullif(pool_row.state_name, ''), 'national') ||
          ':' || payout_row.user_id::text,
        jsonb_build_object(
          'pool_year', p_year,
          'pool_scope', pool_row.pool_scope,
          'state', pool_row.state_name,
          'rank', payout_row.rank_no,
          'percentage', payout_row.weight / weight_sum
        )
      )
      ON CONFLICT (idempotency_key) DO NOTHING;

    END LOOP;

    SELECT coalesce(sum(amount), 0)::numeric(14,2)
    INTO paid
    FROM public.arena_annual_payouts
    WHERE pool_year = p_year
      AND pool_scope = pool_row.pool_scope
      AND state_name = pool_row.state_name;

    IF paid <> pool_row.amount THEN
      RAISE EXCEPTION
        'Annual payout reconciliation failed for %/%: pool %, paid %.',
        pool_row.pool_scope,
        pool_row.state_name,
        pool_row.amount,
        paid;
    END IF;

    UPDATE public.arena_reward_pools
    SET
      distributed_amount = paid,
      status = 'settled',
      settled_at = clock_timestamp()
    WHERE pool_year = p_year
      AND pool_scope = pool_row.pool_scope
      AND state_name = pool_row.state_name;

    total_paid := total_paid + paid;
    settled_count := settled_count + 1;

  END LOOP;

  RETURN jsonb_build_object(
    'year', p_year,
    'paid', total_paid,
    'burned', total_burned,
    'burned_pools', burned_count,
    'settled_pools', settled_count,
    'settled', true
  );
END
$function$;

REVOKE ALL ON FUNCTION
  public.arena_settle_annual_pools(integer)
FROM PUBLIC, anon, authenticated;

COMMIT;
