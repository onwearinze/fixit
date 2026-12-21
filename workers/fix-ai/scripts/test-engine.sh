#!/usr/bin/env sh
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"
"$ROOT/node_modules/.bin/tsc" --strict --target ES2022 --module commonjs --moduleResolution node --outDir "$TMP" src/engine.ts src/knowledge.ts
node - "$TMP/engine.js" <<'NODE'
const assert = require('node:assert/strict');
const { answerFixIt } = require(process.argv[2]);
const locality = answerFixIt({ message: 'How do I verify my locality?' });
assert.equal(locality.intent, 'procedure');
assert.ok(locality.evidence.some(x => x.id === 'locality'));
const referral = answerFixIt({ message: 'How do referrals work?' });
assert.ok(referral.evidence.some(x => x.id === 'referrals'));
const privateQuery = answerFixIt({ message: 'What is my account balance?' });
assert.equal(privateQuery.intent, 'private-account-query');
assert.match(privateQuery.reply, /cannot verify your personal balance/i);
const secret = answerFixIt({ message: 'Can I send you my OTP?' });
assert.equal(secret.intent, 'security-warning');
const unknown = answerFixIt({ message: 'What is the weather on Mars?' });
assert.equal(unknown.needsClarification, true);
assert.equal(unknown.evidence.length, 0);
const followUp = answerFixIt({ message: 'And what about eligibility?', history: [{ role: 'user', content: 'Tell me about locality verification' }] });
assert.ok(followUp.evidence.some(x => x.id === 'locality'));

const publicGuide = answerFixIt({
  message: 'How do I use the public guide to install FixIt on my phone?',
  publicKnowledge: [{
    id: 'public-completeguide',
    title: 'FixIt 9ja Complete Guide',
    text: 'Install FixIt on your phone by opening the official website and using the browser Add to Home screen or Install app option.',
    topics: ['complete guide', 'installation'],
    keywords: ['install', 'phone', 'PWA', 'home screen']
  }]
});
assert.ok(publicGuide.evidence.some(x => x.id === 'public-completeguide'));

const poll = answerFixIt({ message: 'When can I see poll results and who can vote?' });
assert.ok(poll.evidence.some(x => x.id === 'poll-eligibility-results'));
const referralRules = answerFixIt({ message: 'When does a referral earn the 3 points?' });
assert.ok(referralRules.evidence.some(x => x.id === 'referral-qualification'));
const challenge = answerFixIt({ message: 'What is the difference between supporting and challenging a report?' });
assert.ok(challenge.evidence.some(x => x.id === 'report-support-challenge'));
const transfers = answerFixIt({ message: 'Can I transfer my FixIt points to another user?' });
assert.ok(transfers.evidence.some(x => x.id === 'points-transfers'));
const govrep = answerFixIt({ message: 'How do I apply to become a government representative?' });
assert.ok(govrep.evidence.some(x => x.id === 'government-representative'));
console.log('Fix AI engine tests passed (11 scenarios).');
NODE
