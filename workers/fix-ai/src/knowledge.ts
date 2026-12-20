export type KnowledgeEntry = {
  id: string;
  title: string;
  text: string;
  topics: string[];
  keywords: string[];
  steps?: string[];
  caution?: string;
};

export const KNOWLEDGE: KnowledgeEntry[] = [
  {
    id: "mission", title: "What FixIt 9ja does",
    text: "FixIt 9ja is a Nigerian civic participation platform. Its slogan is “9ja is home, let's FixIt.” It helps residents raise community needs, participate in civic activities, support or challenge reports, follow public interventions and engage with verified government representatives.",
    topics: ["about", "mission", "platform", "community", "civic"],
    keywords: ["FixIt", "purpose", "why", "Nigeria", "community"]
  },
  {
    id: "account", title: "Accounts and sign-in",
    text: "A FixIt account is required for account-specific participation. Sign in using the options presented by the live FixIt website or app. Never share your password, one-time password, recovery code or authentication token with anyone, including Fix.",
    topics: ["account", "login", "registration", "security"],
    keywords: ["account", "register", "registration", "sign", "login", "password", "Google", "email"],
    steps: ["Open https://fixit9ja.org.", "Choose the sign-in or account-creation option shown in the app.", "Complete the authentication process using your own account."]
  },
  {
    id: "locality", title: "Locality verification",
    text: "Locality verification connects participation to the community where a user resides. Enter truthful residence information and follow the verification process shown in FixIt. Some participation and reward features may require verified locality. Do not claim to live in a place where you do not reside.",
    topics: ["verification", "locality", "eligibility"],
    keywords: ["verify", "verification", "locality", "location", "ward", "LGA", "GPS", "residence", "unverified"],
    steps: ["Sign in to your FixIt account.", "Open the locality verification option in your profile or the relevant prompt.", "Allow location access when requested, or follow the manual verification instructions presented.", "Wait for the app to confirm the verification result."]
  },
  {
    id: "reports", title: "Community reports",
    text: "Use community reporting to describe a specific public or community need. Provide a clear description, accurate location and relevant evidence where available. Keep reports factual and respectful. Do not publish another person's private information, passwords, phone numbers or confidential records.",
    topics: ["reports", "civic", "evidence"],
    keywords: ["report", "reporting", "issue", "problem", "road", "water", "electricity", "school", "hospital", "photo", "evidence"],
    steps: ["Open the report feature in FixIt.", "Describe the public issue clearly and factually.", "Provide the correct location and supporting evidence if available.", "Review the report for private information before submitting."]
  },
  {
    id: "polls", title: "Polls and civic voting",
    text: "FixIt polls and mock elections are platform civic activities. Their results represent participating FixIt users and must not be presented as official government election results or a statistically representative view of all Nigerians.",
    topics: ["polls", "voting", "civic"],
    keywords: ["poll", "polls", "vote", "voting", "election", "candidate", "ballot", "president", "mock"]
  },
  {
    id: "rewards", title: "Points and rewards",
    text: "FixIt points are internal platform points. They are not cash, cryptocurrency or a guaranteed financial return. Eligibility, qualifying actions, reward allocation and redemption are governed by the current in-app rules and announcements. Fix cannot inspect an individual account balance unless a secure account tool is explicitly provided.",
    topics: ["rewards", "points", "eligibility"],
    keywords: ["reward", "rewards", "point", "points", "earn", "claim", "daily", "prize", "money", "naira", "million"],
    caution: "Do not treat points as cash or assume a reward is guaranteed. Refer to the current official announcement for terms and eligibility."
  },
  {
    id: "referrals", title: "Referrals",
    text: "Use the referral link or code provided inside your FixIt account. Referral credit depends on the current qualification rules and a click or share alone does not guarantee credit. Check the in-app referral section for the current status and conditions.",
    topics: ["referrals", "points", "eligibility"],
    keywords: ["refer", "referral", "invite", "link", "code", "share", "friend"]
  },
  {
    id: "badges", title: "Badges and participation",
    text: "Badges recognise qualifying participation under the rules configured by FixIt. The exact badge criteria and point values can change, so consult the relevant in-app rewards or profile display for current details.",
    topics: ["badges", "rewards", "profile"],
    keywords: ["badge", "badges", "achievement", "status", "profile"]
  },
  {
    id: "government", title: "Government representatives",
    text: "Government Representative status is restricted and requires platform verification or approval. A user's claim of holding public office does not by itself establish verified status or official authority on FixIt.",
    topics: ["government", "verification", "roles"],
    keywords: ["government", "representative", "govrep", "official", "ministry", "chairman", "commissioner"]
  },
  {
    id: "privacy", title: "Privacy and personal information",
    text: "Do not post sensitive personal information about yourself or other people in public reports. FixIt account data and private conversations must remain access-controlled. Fix will not ask for passwords, OTPs, withdrawal PINs, secret keys or authentication tokens.",
    topics: ["privacy", "security"],
    keywords: ["privacy", "private", "personal", "data", "security", "safe", "password", "OTP", "token"],
    caution: "Never share credentials or authentication secrets in a conversation or public report."
  },
  {
    id: "report-support-challenge",
    title: "Supporting and challenging community reports",
    text: "Supporting a report means you believe the reported community need exists. Challenging a report means you dispute its accuracy, location, duplication or current status. Support and challenge are different actions. A vote is not proof that a report is true. Independent verification requires a review record. Report priority is a separate assessment involving community support, verification, urgency, people affected and duration. Critical threats still require human escalation.",
    topics: ["reports", "support", "challenge", "verification", "priority"],
    keywords: ["support report", "challenge report", "dispute", "duplicate", "false report", "accuracy", "urgency", "priority", "verified", "verification"]
  },
  {
    id: "report-location",
    title: "Report locations and evidence",
    text: "A FixIt community report must identify a state and LGA. A ward or community is required for a community-level report and is omitted for an LGA-wide report. State-only report locations are not valid. The platform uses locality boundary data and validates that the selected ward or community belongs to the selected LGA. Provide accurate evidence and do not expose private personal information.",
    topics: ["reports", "location", "evidence"],
    keywords: ["state", "LGA", "ward", "community", "report location", "photo", "evidence", "geography"]
  },
  {
    id: "poll-eligibility-results",
    title: "Poll eligibility, ballots and results",
    text: "FixIt public-issue polls may be scoped to a community, LGA, state or the nation. The server checks a participant's verified profile locality against the poll scope. Presidential mock-election polls are national polls and require a signed-in account with a FixIt-verified locality. Each verified account may cast one ballot per poll. Individual ballots are private. A participant who has voted may view aggregate results after the poll reaches at least 20 ballots; participants who have not voted cannot view those results. Administrators may inspect aggregate results while a poll is running. FixIt polls and mock elections are not official government election results.",
    topics: ["polls", "voting", "eligibility", "privacy", "results"],
    keywords: ["poll", "vote", "ballot", "20 votes", "20 ballots", "results", "presidential", "mock election", "scope", "one vote", "voting eligibility"]
  },
  {
    id: "referral-qualification",
    title: "Referral qualification and points",
    text: "Each FixIt account has a referral code and link. A referral qualifies only when the referred account reaches locality_verified status at LGA or Community verification level. A qualified referral earns the referrer a one-time 3-point award. Sharing or clicking a link alone does not qualify. Pending referrals have not yet met the verification requirement. Later locality changes do not cancel an already qualified referral. An administrator may revoke an awarded referral only through the authorised review process, with a reason and audit record.",
    topics: ["referrals", "rewards", "verification", "eligibility"],
    keywords: ["referral", "referrals", "3 points", "three points", "qualify", "qualified", "pending", "LGA verification", "community verification", "referral code", "referral link"]
  },
  {
    id: "points-qualification",
    title: "How qualifying points are determined",
    text: "FixIt distinguishes total reward points, points earned, qualified reward points, points received through transfers and the current points balance. These figures are not interchangeable. Report-linked points qualify according to the report's current outcome and the ledger record. For a rejected report, the current challenger may qualify for three challenge points in total under the documented award flow; support awards on a rejected report are reversed. Exact account totals must be checked in the signed-in profile and rewards display.",
    topics: ["rewards", "points", "reports", "qualification"],
    keywords: ["qualifying points", "qualified points", "points balance", "earned points", "report points", "rejected report", "challenge points", "support reversal", "ledger"]
  },
  {
    id: "points-transfers",
    title: "FixIt points transfers",
    text: "FixIt point transfers are internal platform-point transfers between FixIt accounts. They are not cryptocurrency, blockchain transactions, cash withdrawals or external wallet transfers. Transfers require locality verification and depend on the relevant feature controls being enabled. Only qualifying transferable points may be transferred. A public FixIt ID is designed to let another member identify the recipient without exposing an email address, phone number or database account ID. If transfers are unavailable in the app, do not assume they are enabled.",
    topics: ["points", "transfers", "privacy", "eligibility"],
    keywords: ["transfer", "send points", "receive points", "FixIt ID", "public ID", "wallet", "withdraw", "blockchain", "crypto"]
  },
  {
    id: "government-representative",
    title: "Government Representative applications and claims",
    text: "A locality-verified Concerned Citizen may apply for the Government Representative role by providing the requested government body, designation, state, contact details, explanation and supporting documents. An application does not grant the role automatically; authorised administrators review, approve, reject or revoke it. Approved representatives may submit a government status claim with public supporting evidence only for reports within their approved state. They cannot edit the underlying report. Locality-verified users may assess a claim as True, False or No evidence. Individual assessments are private and the public sees aggregate counts.",
    topics: ["government", "representatives", "roles", "verification"],
    keywords: ["govrep", "government representative", "apply", "application", "designation", "government body", "status claim", "true", "false", "no evidence"]
  },
  {
    id: "account-deletion",
    title: "Account privacy and deletion",
    text: "Users should use the account and privacy controls provided in FixIt for account-related requests. Fix AI cannot inspect or delete an account on a user's behalf. Do not share passwords, OTPs, recovery codes, withdrawal PINs or authentication tokens in chat. Public report content and account records may have different retention and deletion rules; consult the current privacy policy and in-app controls rather than assuming that deleting an account removes every public or legally retained record.",
    topics: ["privacy", "account", "security", "deletion"],
    keywords: ["delete account", "account deletion", "erase account", "remove account", "personal data", "privacy policy", "retention"]
  },
  {
    id: "locality-review",
    title: "Locality verification review",
    text: "Locality verification is used to connect participation to a user's actual residence. Users should provide truthful state, LGA and community information and follow the GPS or manual process presented by FixIt. A submitted verification request may require review; submission alone does not mean it has been approved. Do not claim that all Nigerian localities have active field verification coverage. Check the account profile for the current verification status.",
    topics: ["locality", "verification", "account", "eligibility"],
    keywords: ["manual verification", "GPS verification", "verification request", "pending verification", "locality status", "residence", "field verification"]
  },
  {
    id: "support", title: "When Fix does not know",
    text: "The live FixIt interface and official in-app guides are the source of truth for current feature availability, exact point values, eligibility thresholds and changing policies. If a detail is not present in this knowledge base, Fix should say it cannot verify the current rule rather than invent an answer.",
    topics: ["help", "support", "guides"],
    keywords: ["help", "guide", "support", "how", "where", "cannot", "issue", "problem"]
  }
];
