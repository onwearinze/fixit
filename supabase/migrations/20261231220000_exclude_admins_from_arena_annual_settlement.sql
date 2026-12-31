-- Exclude administrator accounts from both national and state annual Arena payouts.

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
BEGIN
  FOR pool_row IN
    SELECT *
    FROM public.arena_reward_pools
    WHERE pool_year = p_year AND status = 'open'
    ORDER BY pool_scope, state_name
    FOR UPDATE
  LOOP
    pool_cents := round(pool_row.amount * 100)::bigint;

    CREATE TEMPORARY TABLE IF NOT EXISTS arena_annual_rank_work(
      user_id uuid,
      rank_no integer,
      score bigint,
      elapsed bigint,
      weight numeric,
      base_cents bigint
    ) ON COMMIT DROP;

    TRUNCATE TABLE arena_annual_rank_work;

    IF pool_row.pool_scope = 'national' THEN
      INSERT INTO arena_annual_rank_work(user_id, rank_no, score, elapsed)
      SELECT
        user_id,
        row_number() OVER (ORDER BY score DESC, elapsed ASC, user_id),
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
      INSERT INTO arena_annual_rank_work(user_id, rank_no, score, elapsed)
      SELECT
        user_id,
        row_number() OVER (ORDER BY score DESC, elapsed ASC, user_id),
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

    IF weight_sum = 0 THEN
      RAISE EXCEPTION
        'No eligible winners for % pool % in year %; pool remains open.',
        pool_row.pool_scope,
        pool_row.state_name,
        p_year;
    END IF;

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
    SET base_cents = floor(pool_cents * weight / weight_sum)::bigint;

    SELECT pool_cents - coalesce(sum(base_cents), 0)
    INTO remainder_cents
    FROM arena_annual_rank_work;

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
      + CASE WHEN o.cent_order <= remainder_cents THEN 1 ELSE 0 END
    FROM ordered o
    WHERE o.user_id = w.user_id;

    FOR payout_row IN
      SELECT *
      FROM arena_annual_rank_work
      ORDER BY rank_no
    LOOP
      INSERT INTO public.arena_annual_payouts(
        pool_year,
        pool_scope,
        state_name,
        user_id,
        rank,
        percentage,
        amount
      )
      VALUES(
        p_year,
        pool_row.pool_scope,
        pool_row.state_name,
        payout_row.user_id,
        payout_row.rank_no,
        payout_row.weight / weight_sum,
        payout_row.base_cents / 100.0
      )
      ON CONFLICT(pool_year, pool_scope, state_name, user_id)
      DO UPDATE SET
        rank = excluded.rank,
        percentage = excluded.percentage,
        amount = excluded.amount;

      INSERT INTO public.community_points_ledger(
        user_id,
        points,
        event_type,
        idempotency_key,
        details
      )
      VALUES(
        payout_row.user_id,
        payout_row.base_cents / 100.0,
        'arena_annual_payout',
        'arena-annual-payout:' || p_year::text || ':' ||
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
      ON CONFLICT(idempotency_key) DO NOTHING;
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
  END LOOP;

  RETURN jsonb_build_object(
    'year', p_year,
    'paid', total_paid,
    'settled', true
  );
END
$function$;
