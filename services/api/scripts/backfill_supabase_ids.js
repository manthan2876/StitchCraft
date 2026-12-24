import 'dotenv/config';
import { createClient } from '@supabase/supabase-js';
import User from '../models/User.js';

const apply = process.argv.includes('--apply');
const perPage = 1000;

if (!process.env.SUPABASE_URL || !process.env.SUPABASE_SERVICE_ROLE_KEY) {
  console.error('SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are required.');
  process.exit(1);
}

const admin = createClient(
  process.env.SUPABASE_URL,
  process.env.SUPABASE_SERVICE_ROLE_KEY,
  { auth: { autoRefreshToken: false, persistSession: false } },
);

const linked = [];
const alreadyLinked = [];
const missingProfile = [];
const conflicts = [];
const failures = [];
const unverified = [];

let page = 1;
let hasMore = true;

while (hasMore) {
  const { data, error } = await admin.auth.admin.listUsers({ page, perPage });
  if (error) {
    console.error('Failed to list Supabase users:', error.message);
    process.exit(1);
  }

const users = data?.users || [];
  for (const supabaseUser of users) {
    const email = supabaseUser.email ? supabaseUser.email.toLowerCase() : null;
    if (!email) continue;

    if (!supabaseUser.email_confirmed_at) {
      unverified.push({ email, supabaseId: supabaseUser.id });
      continue;
    }

    try {
      const user = await User.findOne({ email });
      if (!user) {
        missingProfile.push({ email, supabaseId: supabaseUser.id });
        continue;
      }
      if (user.supabaseId && String(user.supabaseId) !== String(supabaseUser.id)) {
        conflicts.push({ email, existing: user.supabaseId, supabaseId: supabaseUser.id });
        continue;
      }
      if (user.supabaseId) {
        alreadyLinked.push({ email, supabaseId: user.supabaseId });
        continue;
      }
      if (apply) {
        await User.updateOne({ _id: user._id }, { $set: { supabaseId: supabaseUser.id } });
        linked.push({ email, supabaseId: supabaseUser.id });
      } else {
        linked.push({ email, supabaseId: supabaseUser.id, dryRun: true });
      }
    } catch (error) {
      failures.push({ email, error: error.message });
    }
  }

  hasMore = users.length === perPage;
  page += 1;
}

console.log(`Mode: ${apply ? 'APPLY' : 'DRY RUN'}`);
console.log(`Linkable: ${linked.length}`);
console.log(`Already linked: ${alreadyLinked.length}`);
console.log(`Missing profile: ${missingProfile.length}`);
console.log(`Unverified: ${unverified.length}`);
console.log(`Conflicts: ${conflicts.length}`);
console.log(`Failures: ${failures.length}`);

if (linked.length) console.table(linked);
if (missingProfile.length) console.table(missingProfile);
if (unverified.length) console.table(unverified);
if (conflicts.length) console.table(conflicts);
if (failures.length) console.table(failures);

if (!apply) {
  console.log('\nRe-run with --apply after reviewing the dry-run output.');
}
