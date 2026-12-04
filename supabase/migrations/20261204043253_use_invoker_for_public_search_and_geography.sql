CREATE OR REPLACE FUNCTION public.fixit_search(p_query text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='public' AS $$
DECLARE q text:=lower(trim(COALESCE(p_query,''))); r jsonb; p jsonb;
BEGIN
 IF length(q)<2 THEN RETURN jsonb_build_object('reports','[]'::jsonb,'polls','[]'::jsonb); END IF;
 SELECT COALESCE(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO r FROM (
  SELECT * FROM public.needs_with_metrics
  WHERE lower(concat_ws(' ',title,description,state,lga,community,category)) LIKE '%'||q||'%'
  ORDER BY created_at DESC LIMIT 100
 ) x;
 SELECT COALESCE(jsonb_agg(to_jsonb(x)),'[]'::jsonb) INTO p FROM (
  SELECT id,title,description,poll_type,geographic_scope,state,lga,community,starts_at,ends_at,status
  FROM public.voting_polls WHERE status='published' AND lower(concat_ws(' ',title,description,poll_type,geographic_scope,state,lga,community)) LIKE '%'||q||'%'
  ORDER BY created_at DESC LIMIT 50
 ) x;
 RETURN jsonb_build_object('reports',r,'polls',p);
END $$;
CREATE OR REPLACE FUNCTION public.get_fixit_lgas(p_state text)
RETURNS TABLE(lga_name text) LANGUAGE sql STABLE SECURITY INVOKER SET search_path='public' AS $$
 SELECT DISTINCT lga FROM public.nigeria_ward_boundaries WHERE lower(state)=lower(p_state) AND boundary IS NOT NULL ORDER BY lga;
$$;
CREATE OR REPLACE FUNCTION public.get_fixit_wards(p_state text,p_lga text)
RETURNS TABLE(ward_name text) LANGUAGE sql STABLE SECURITY INVOKER SET search_path='public' AS $$
 SELECT DISTINCT ward FROM public.nigeria_ward_boundaries WHERE lower(state)=lower(p_state) AND lower(lga)=lower(p_lga) AND boundary IS NOT NULL ORDER BY ward;
$$;
