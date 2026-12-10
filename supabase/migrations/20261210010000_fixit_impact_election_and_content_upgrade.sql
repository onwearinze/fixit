-- FixIt impact register and broader mock-election support.
ALTER TABLE public.voting_polls DROP CONSTRAINT IF EXISTS voting_polls_poll_type_check;
ALTER TABLE public.voting_polls DROP CONSTRAINT IF EXISTS presidential_poll_must_be_national;
ALTER TABLE public.voting_polls ADD COLUMN IF NOT EXISTS election_level text;
ALTER TABLE public.voting_polls ADD CONSTRAINT voting_polls_poll_type_check CHECK (poll_type IN ('presidential_election','community_issue','election'));
ALTER TABLE public.voting_polls ADD CONSTRAINT voting_poll_election_scope_valid CHECK (
  poll_type <> 'election' OR
  (election_level = 'presidential' AND geographic_scope = 'national') OR
  (election_level = 'governorship' AND geographic_scope = 'state') OR
  (election_level = 'senatorial' AND geographic_scope IN ('state','lga')) OR
  (election_level = 'house_of_representatives' AND geographic_scope IN ('state','lga')) OR
  (election_level = 'state_assembly' AND geographic_scope IN ('state','lga')) OR
  (election_level = 'lga_chairmanship' AND geographic_scope = 'lga') OR
  (election_level = 'other')
);

CREATE TABLE IF NOT EXISTS public.fixit_impact_projects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 5 AND 160),
  summary text NOT NULL CHECK (length(trim(summary)) BETWEEN 10 AND 3000),
  state text NOT NULL,
  lga text,
  community text,
  category text NOT NULL DEFAULT 'Community development',
  status text NOT NULL DEFAULT 'proposed' CHECK (status IN ('proposed','assessing','approved','fundraising','funded','in_progress','completed','paused','cancelled')),
  budget_amount numeric(14,2),
  amount_raised numeric(14,2) NOT NULL DEFAULT 0 CHECK (amount_raised >= 0),
  currency text NOT NULL DEFAULT 'NGN',
  public_partner text,
  evidence_urls text[] NOT NULL DEFAULT '{}',
  linked_need_id uuid REFERENCES public.needs(id) ON DELETE SET NULL,
  target_date date,
  completed_at timestamptz,
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.fixit_impact_updates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.fixit_impact_projects(id) ON DELETE CASCADE,
  update_text text NOT NULL CHECK (length(trim(update_text)) BETWEEN 5 AND 3000),
  status text,
  evidence_urls text[] NOT NULL DEFAULT '{}',
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.fixit_impact_projects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fixit_impact_updates ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS fixit_impact_projects_public_read ON public.fixit_impact_projects;
CREATE POLICY fixit_impact_projects_public_read ON public.fixit_impact_projects FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS fixit_impact_projects_admin_write ON public.fixit_impact_projects;
CREATE POLICY fixit_impact_projects_admin_write ON public.fixit_impact_projects FOR ALL TO authenticated USING (public.is_admin() AND (auth.jwt()->>'aal') = 'aal2') WITH CHECK (public.is_admin() AND (auth.jwt()->>'aal') = 'aal2');
DROP POLICY IF EXISTS fixit_impact_updates_public_read ON public.fixit_impact_updates;
CREATE POLICY fixit_impact_updates_public_read ON public.fixit_impact_updates FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS fixit_impact_updates_admin_write ON public.fixit_impact_updates;
CREATE POLICY fixit_impact_updates_admin_write ON public.fixit_impact_updates FOR ALL TO authenticated USING (public.is_admin() AND (auth.jwt()->>'aal') = 'aal2') WITH CHECK (public.is_admin() AND (auth.jwt()->>'aal') = 'aal2');
GRANT SELECT ON public.fixit_impact_projects, public.fixit_impact_updates TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.fixit_impact_projects, public.fixit_impact_updates TO authenticated;
CREATE INDEX IF NOT EXISTS fixit_impact_projects_status_created_idx ON public.fixit_impact_projects(status, created_at DESC);
CREATE INDEX IF NOT EXISTS fixit_impact_updates_project_created_idx ON public.fixit_impact_updates(project_id, created_at DESC);

-- Append release-specific information to the admin-editable About page without
-- discarding content already maintained by administrators.
DO $$
DECLARE
  supplement text := E'\n\n## Additional live capabilities and development roadmap\n\n### Broader mock elections\nFixIt 9ja supports configurable mock election exercises beyond presidential polls. Administrators can configure governorship, senatorial, House of Representatives, State Assembly, LGA chairmanship and other election exercises, with geographic eligibility matched to the relevant scope. These are independent civic research exercises, not official elections.\n\n### Referral rewards and internal points transfers\nThe referral programme rewards a referrer with three FixIt points when the referred participant reaches the required LGA or Community verification level. Users can also transfer eligible FixIt points internally to another member using the recipient\'s public FixIt ID. Points are platform participation units; they are not cash, a bank balance or a promise of financial return.\n\n### Impact and intervention tracker\nThe Impact area publishes community intervention projects, their location, status, linked community reports, approved public partner information, disclosed budgets and funds raised, dated progress updates and supporting evidence where available. Project records are maintained by authorised administrators. Published figures are supplied for transparency and are not independently audited unless expressly stated.\n\n### Take a Tour and contextual guides\nThe Take a Tour guides explain locality verification, report submission, civic voting, report support and challenges, Government Representative claims, and profile tools including public FixIt ID, points transfers, referral codes and links, PIN setup and the FixIt Token information area. Users can skip guides or disable specific reminders. Guides remain accessible from the website footer.\n\n### Solana ecosystem exploration\nFixIt uses a Solana-inspired visual accent as a design reference. A future on-chain deployment and Solana wallet connectivity are being explored, but the website is not represented as currently deployed on-chain. The FixIt Token area is informational only: no token issuance, market value, cash redemption or financial return is promised.\n\n### Upcoming development\nPlanned work includes further expansion of the public impact and intervention register, stronger abuse-prevention safeguards, and research into possible on-chain infrastructure. Planned features are not available until formally released.';
BEGIN
  UPDATE public.site_content
     SET body = coalesce(body,'') || supplement,
         updated_at = now()
   WHERE content_key = 'about'
     AND position('Additional live capabilities and development roadmap' in body) = 0;
END $$;

-- Preserve the existing rule for presidential mock elections.
ALTER TABLE public.voting_polls
ADD CONSTRAINT presidential_poll_must_be_national
CHECK (
  poll_type <> 'presidential_election'
  OR geographic_scope = 'national'
);
