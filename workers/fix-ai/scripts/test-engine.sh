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
console.log('Fix AI engine tests passed (6 scenarios).');
NODE
