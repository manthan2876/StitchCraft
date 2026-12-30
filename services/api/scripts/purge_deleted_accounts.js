/**
 * Permanently purges shops whose 30-day deletion grace period has expired:
 *   1. Removes garment photos & shop logo from Supabase Storage.
 *   2. Deletes the shop row (cascading all shop-scoped records).
 *   3. Deletes the owner's Supabase Auth user.
 *
 * Usage:
 *   node scripts/purge_deleted_accounts.js          # dry run (report only)
 *   node scripts/purge_deleted_accounts.js --apply  # permanently purge
 */
import 'dotenv/config';
import { supabase } from '../src/config/supabase.js';

const apply = process.argv.includes('--apply');
const PHOTO_BUCKET = process.env.PHOTO_UPLOAD_BUCKET || 'maap-images';
const PROFILE_BUCKET = process.env.PROFILE_UPLOAD_BUCKET || 'profile-images';

async function main() {
  const { data: shops, error } = await supabase.rpc('get_shops_ready_for_purge');
  if (error) throw error;

  const list = shops || [];
  console.log(`Found ${list.length} shop(s) eligible for permanent purge.`);

  let purged = 0;
  for (const shop of list) {
    console.log(
      `[PURGE] shop=${shop.shop_id} owner=${shop.owner_id} name="${shop.name}" purge_after_at=${shop.purge_after_at}`,
    );
    if (!apply) continue;

    try {
      // 1. Collect garment photo storage paths and remove them.
      const { data: photos } = await supabase
        .from('garment_photos')
        .select('storage_path')
        .eq('shop_id', shop.shop_id);
      const photoPaths = (photos || []).map((p) => p.storage_path).filter(Boolean);
      if (photoPaths.length > 0) {
        const { error: rmErr } = await supabase.storage.from(PHOTO_BUCKET).remove(photoPaths);
        if (rmErr) console.warn(`  -> photo cleanup warning (${shop.shop_id}):`, rmErr.message);
      }

      // 2. Remove shop logo if stored in profile bucket.
      const { data: shopRow } = await supabase
        .from('shops')
        .select('logo_path')
        .eq('id', shop.shop_id)
        .maybeSingle();
      if (shopRow?.logo_path) {
        const { error: logoErr } = await supabase.storage.from(PROFILE_BUCKET).remove([shopRow.logo_path]);
        if (logoErr) console.warn(`  -> logo cleanup warning (${shop.shop_id}):`, logoErr.message);
      }

      // 3. Delete shop row (FK ON DELETE CASCADE clears domain tables).
      const { error: delShopErr } = await supabase
        .from('shops')
        .delete()
        .eq('id', shop.shop_id);
      if (delShopErr) throw delShopErr;

      // 4. Delete Supabase Auth user.
      const { error: delUserErr } = await supabase.auth.admin.deleteUser(shop.owner_id);
      if (delUserErr && !/not found/i.test(delUserErr.message || '')) {
        throw delUserErr;
      }

      purged++;
      console.log(`  -> purged successfully.`);
    } catch (err) {
      console.error(`  -> FAILED to purge shop=${shop.shop_id}:`, err.message);
    }
  }

  console.log(
    apply
      ? `Purge complete. Purged ${purged}/${list.length} shop(s).`
      : 'Dry run complete — pass --apply to permanently purge.',
  );
}

main().catch((err) => {
  console.error('Purge job failed:', err);
  process.exit(1);
});
