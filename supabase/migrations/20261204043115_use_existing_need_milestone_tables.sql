-- The live schema already has need_milestones and need_milestone_updates with audit history.
-- Remove the duplicate table introduced by the initial reconciliation; it was empty.
DROP TABLE public.report_milestones;
