/**
 * Recovers a shop & owner account during the 30-day deletion grace period:
 *   1. Clears shops.deletion_requested_at and shops.purge_after_at.
 *   2. Unbans the Supabase Auth user so they can sign in again.
 *
 * Usage:
 *   node scripts/recover_deleted_account.js <owner_user_id_or_shop_id>
 */
import 'dotenv/config';
import { supabase } from '../src/config/supabase.js';

const target = process.argv[2];
if (!target) {
  console.error('Usage: node scripts/recover_deleted_account.js <owner_user_id_or_shop_id>');
  process.exit(1);
}

async function main() {
  const { data: shop, error } = await supabase
    .from('shops')
    .select('id,owner_id,name,deletion_requested_at,purge_after_at')
    .or(`id.eq.${target},owner_id.eq.${target}`)
    .maybeSingle();
  if (error) throw error;
  if (!shop) {
    console.error(`No shop found matching id or owner_id: ${target}`);
    process.exit(1);
  }

  if (!shop.purge_after_at) {
    console.log(`Shop "${shop.name}" (${shop.id}) is not scheduled for deletion.`);
    return;
  }

  const purgeDate = new Date(shop.purge_after_at);
  if (purgeDate.getTime() <= Date.now()) {
    console.warn(`Warning: purge_after_at (${shop.purge_after_at}) has already passed.`);
  }

  const { error: updateErr } = await supabase
    .from('shops')
    .update({ deletion_requested_at: null, purge_after_at: null })
    .eq('id', shop.id);
  if (updateErr) throw updateErr;

  const { error: unbanErr } = await supabase.auth.admin.updateUserById(shop.owner_id, {
    ban_duration: 'none',
  });
  if (unbanErr) throw unbanErr;

  console.log(`Recovered shop "${shop.name}" (${shop.id}) and unbanned owner ${shop.owner_id}.`);
}

main().catch((err) => {
  console.error('Recovery failed:', err);
  process.exit(1);
});
