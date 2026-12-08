# FixIt product notes

## Product promise
Community needs can be reported publicly, supported or challenged by verified residents of the affected locality, independently reviewed, prioritised and connected to a government or FixIt intervention pathway.

## Non-negotiable distinctions
- Support means the voter believes the need exists.
- Challenge means the voter disputes the accuracy, location, duplication or current status of the report.
- Priority is a separate assessment of urgency, reach, duration, verification and community support.
- A vote is not proof. A verified status requires an independent review record.
- An app launch across Nigeria does not imply field verification coverage across all LGAs.

## Priority model
The proposed score uses community support (25%), independent verification (25%), urgency (25%), people affected (15%) and duration (10%). Scores and thresholds must be publicly documented, tested for bias and periodically recalibrated. Critical threats require a human escalation path regardless of vote count.

## National launch strategy
Make the PWA accessible nationwide, while clearly publishing where verification and intervention partners are operational. Expand field capacity in phases. Do not imply that every locality has an active FixIt officer.

## Democratic voting and public-issue research
- Voting is a separate workspace from community-needs reports.
- Administrators can create presidential mock-election polls and public-issue polls, add ballot choices, schedule opening and closing times, and publish or cancel polls.
- Presidential mock elections are national polls. Participation requires a signed-in account with a FixIt-verified locality.
- Public-issue polls may be scoped to a community, LGA, state or the nation. The server checks the verified profile locality against the poll scope before accepting a ballot.
- Each verified account may cast one ballot per poll. A database uniqueness constraint is the final enforcement point; client-side button disabling is only a convenience.
- Ballots are not directly readable by users. Results are returned as aggregate counts after a poll closes; administrators may inspect aggregates while a poll is running.
- Optional gender is stored separately from the public-readable profile. It is never used for locality verification or voting eligibility.
- Results can include candidate/option totals and gender, state and LGA distributions. Demographic groups with fewer than five ballots are suppressed in the breakdowns to reduce re-identification risk.
- The current account-level uniqueness rule does not by itself stop one person from creating multiple accounts. Layered device and network abuse controls remain a pre-launch workstream; IP data should be hashed server-side, short-lived and never treated as conclusive proof of identity.


## Public search and locality-aware reports
- Visitors and signed-in users can search reports by issue, description, location and category, and search published voting exercises by title, subject and location.
- Report locations must include a state and LGA. A ward/community is required for a community report and omitted for an LGA-wide report; state-only reports are not valid.
- State → LGA → ward/community selectors are populated from the official Nigerian locality boundary tables. The database validates state/LGA and ward/LGA consistency independently of the client.

## Government representatives
- A locality-verified Concerned Citizen may apply for the `govrep` role, providing WhatsApp contact, state, government body, designation, optional official email, explanation and supporting documents.
- Admins approve, reject or revoke applications. Application documents are private and available to the applicant and admins only.
- Approved representatives may submit a government status claim and supporting public evidence only for reports in their approved state. They cannot edit the underlying report.
- Locality-verified users may assess each claim as True, False or No evidence. Individual assessments are private; the public sees aggregate counts.

## Report milestones
- Admins manage report milestones and publish dated progress updates with evidence. Public report pages show the milestone timeline and supporting evidence.
- The existing `need_milestones` and `need_milestone_updates` tables are authoritative; do not create parallel milestone tables.

## Poll results visibility
- Individual ballots remain private. Results are visible to an administrator or to a participant who has voted once the poll has at least 20 ballots.
- Participants who have not voted cannot view results. The frontend checks for newly unlocked results automatically while the poll is open.
