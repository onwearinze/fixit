import fs from 'node:fs';
import path from 'node:path';

const appPath = path.resolve('src/App.tsx');
const cssPath = path.resolve('src/styles.css');
if (!fs.existsSync(appPath) || !fs.existsSync(cssPath)) {
  console.error('Run this script from the FixIt repository root. Required src/App.tsx and src/styles.css were not found.');
  process.exit(1);
}
let app = fs.readFileSync(appPath, 'utf8');
let css = fs.readFileSync(cssPath, 'utf8');
const importLine = "import {FixAssistant} from './components/FixAssistant';";
if (!app.includes(importLine)) {
  const importAnchor = "import {supabase,configured} from './lib/supabase';";
  if (!app.includes(importAnchor)) throw new Error('Could not find the known Supabase import anchor. No files changed.');
  app = app.replace(importAnchor, importAnchor + '\n' + importLine);
}
const renderAnchor = "<MfaChallengeGate flash={flash} isAdmin={profile?.role==='admin'}/>";
if (!app.includes('<FixAssistant userId={profile?.id||null}/>')) {
  if (!app.includes(renderAnchor)) throw new Error('Could not find the known authenticated App render anchor. No files changed.');
  app = app.replace(renderAnchor, '<FixAssistant userId={profile?.id||null}/>' + renderAnchor);
}
const cssImport = "@import './components/fix-assistant.css';";
if (!css.includes(cssImport)) css = cssImport + '\n' + css;
fs.writeFileSync(appPath, app);
fs.writeFileSync(cssPath, css);
console.log('Fix AI UI integrated. No existing application code was replaced.');
