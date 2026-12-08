DROP POLICY IF EXISTS "profiles authenticated read" ON public.profiles;
CREATE POLICY "profiles owner and admin read"
ON public.profiles FOR SELECT TO authenticated
USING (id=(SELECT auth.uid()) OR public.is_admin());