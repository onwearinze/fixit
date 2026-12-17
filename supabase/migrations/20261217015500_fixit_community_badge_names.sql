-- Standardise the public reward badge names without changing point thresholds.
-- Beginner remains the first earned badge; zero qualifying points remains New Contributor.
CREATE OR REPLACE FUNCTION public.community_badge_for_points(p_points bigint)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN COALESCE(p_points, 0) >= 10000000 THEN 'Community OG'
    WHEN COALESCE(p_points, 0) >= 1000000 THEN 'Community Champion'
    WHEN COALESCE(p_points, 0) >= 100000 THEN 'Change Maker'
    WHEN COALESCE(p_points, 0) >= 10000 THEN 'Community Advocate'
    WHEN COALESCE(p_points, 0) >= 1000 THEN 'Contributor'
    WHEN COALESCE(p_points, 0) >= 1 THEN 'Beginner'
    ELSE 'New Contributor'
  END;
$$;

-- Recalculate public badges using the platform's existing qualifying-point rules.
DO $$
DECLARE member record;
BEGIN
  FOR member IN SELECT id FROM public.profiles LOOP
    PERFORM public.fixit_refresh_qualifying_badge(member.id);
  END LOOP;
END;
$$;
