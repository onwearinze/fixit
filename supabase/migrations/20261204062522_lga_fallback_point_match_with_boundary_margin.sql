-- Final deployed definition of submit_locality_location_request.
CREATE OR REPLACE FUNCTION public.submit_locality_location_request(p_evidence_note text,p_latitude double precision DEFAULT NULL,p_longitude double precision DEFAULT NULL,p_accuracy_m double precision DEFAULT NULL,p_location_captured_at timestamptz DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='public','extensions' AS $$
DECLARE prof public.profiles%ROWTYPE; ward_record public.nigeria_ward_boundaries%ROWTYPE; lga_record public.nigeria_lga_boundaries%ROWTYPE; request_id uuid; verified_level text:='none'; point_geom geometry; boundary_margin_m double precision;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Please sign in first.'; END IF;
 IF length(trim(coalesce(p_evidence_note,'')))<10 THEN RAISE EXCEPTION 'Please provide an explanation of at least 10 characters.'; END IF;
 SELECT * INTO prof FROM public.profiles WHERE id=auth.uid() FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'User profile not found.'; END IF;
 IF p_latitude BETWEEN -90 AND 90 AND p_longitude BETWEEN -180 AND 180 AND p_accuracy_m>0 AND p_accuracy_m<=2500 AND p_location_captured_at>=now()-interval '5 minutes' AND p_location_captured_at<=now()+interval '1 minute' THEN
  point_geom:=ST_SetSRID(ST_MakePoint(p_longitude,p_latitude),4326);
  SELECT * INTO ward_record FROM public.nigeria_ward_boundaries w WHERE w.boundary IS NOT NULL AND ST_Covers(w.boundary,point_geom) LIMIT 1;
  IF FOUND AND lower(trim(prof.state))=lower(trim(ward_record.state)) AND lower(trim(prof.lga))=lower(trim(ward_record.lga)) AND lower(trim(prof.community))=lower(trim(ward_record.ward)) AND p_accuracy_m<=100 THEN
   verified_level:='community';
  ELSE
   SELECT * INTO lga_record FROM public.nigeria_lga_boundaries l WHERE lower(trim(l.state_name))=lower(trim(prof.state)) AND lower(trim(l.lga_name))=lower(trim(prof.lga)) AND ST_Covers(l.boundary,point_geom) LIMIT 1;
   IF FOUND THEN SELECT ST_Distance(point_geom::geography,ST_Boundary(lga_record.boundary)::geography) INTO boundary_margin_m; IF boundary_margin_m>=greatest(100.0,p_accuracy_m*0.10) THEN verified_level:='lga'; END IF; END IF;
  END IF;
 END IF;
 INSERT INTO public.locality_verification_requests(user_id,state,lga,community,evidence_note,status,latitude,longitude,accuracy_m,location_captured_at,matched_ward_objectid,reviewed_at)
 VALUES(auth.uid(),prof.state,prof.lga,prof.community,trim(p_evidence_note),CASE WHEN verified_level<>'none' THEN 'approved' ELSE 'pending' END,p_latitude,p_longitude,p_accuracy_m,p_location_captured_at,CASE WHEN ward_record.objectid IS NOT NULL THEN ward_record.objectid ELSE NULL END,CASE WHEN verified_level<>'none' THEN now() ELSE NULL END)
 ON CONFLICT(user_id) WHERE status='pending' DO UPDATE SET state=EXCLUDED.state,lga=EXCLUDED.lga,community=EXCLUDED.community,evidence_note=EXCLUDED.evidence_note,latitude=EXCLUDED.latitude,longitude=EXCLUDED.longitude,accuracy_m=EXCLUDED.accuracy_m,location_captured_at=EXCLUDED.location_captured_at,matched_ward_objectid=EXCLUDED.matched_ward_objectid,status=EXCLUDED.status,reviewed_at=EXCLUDED.reviewed_at,review_note=CASE WHEN verified_level='community' THEN 'Automatically verified: GPS accurately matched the declared ward.' WHEN verified_level='lga' THEN 'Automatically verified at LGA level: GPS point is inside the declared LGA and safely away from its boundary; ward not established.' ELSE NULL END
 RETURNING id INTO request_id;
 IF verified_level<>'none' THEN UPDATE public.profiles SET locality_verified=true,locality_verification_level=verified_level,updated_at=now() WHERE id=auth.uid(); END IF;
 UPDATE public.locality_verification_requests SET location_result=CASE WHEN verified_level='community' THEN 'community_verified' WHEN verified_level='lga' THEN 'lga_verified' WHEN ward_record.objectid IS NOT NULL THEN 'ward_mismatch_or_low_accuracy' ELSE 'manual_review' END,verification_method=CASE WHEN verified_level='community' THEN 'gps_ward_boundary' WHEN verified_level='lga' THEN 'gps_lga_point_with_boundary_margin' ELSE 'manual' END WHERE id=request_id;
 INSERT INTO public.audit_logs(actor_id,action,entity_type,entity_id,details) VALUES(auth.uid(),CASE WHEN verified_level='community' THEN 'locality_auto_verified_community' WHEN verified_level='lga' THEN 'locality_auto_verified_lga' ELSE 'locality_manual_review_required' END,'locality_verification_request',request_id,jsonb_build_object('verification_level',verified_level,'matched_ward_objectid',ward_record.objectid,'accuracy_m',p_accuracy_m,'lga_boundary_margin_m',boundary_margin_m,'automatic_match',verified_level<>'none'));
 RETURN jsonb_build_object('success',true,'automatic_verification',verified_level<>'none','verification_level',verified_level,'message',CASE WHEN verified_level='community' THEN 'Your community locality has been automatically verified.' WHEN verified_level='lga' THEN 'Your LGA has been automatically verified. Community-level voting remains unavailable until your ward is verified.' ELSE 'Your request has been sent for manual locality review.' END);
END; $$;
REVOKE ALL ON FUNCTION public.submit_locality_location_request(text,double precision,double precision,double precision,timestamptz) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.submit_locality_location_request(text,double precision,double precision,double precision,timestamptz) TO authenticated;
