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
    id: "support", title: "When Fix does not know",
    text: "The live FixIt interface and official in-app guides are the source of truth for current feature availability, exact point values, eligibility thresholds and changing policies. If a detail is not present in this knowledge base, Fix should say it cannot verify the current rule rather than invent an answer.",
    topics: ["help", "support", "guides"],
    keywords: ["help", "guide", "support", "how", "where", "cannot", "issue", "problem"]
  }
];
