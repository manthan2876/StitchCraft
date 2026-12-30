/**
 * Permanently purges StitchCraft v3 shops whose 30-day deletion grace period has expired:
 *   1. Removes garment photos (cloth/sample/design), garment_types sample images, and shop logo from Storage.
 *   2. Deletes the shop row (cascading all shop-scoped v3 tables).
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
  const nowIso = new Date().toISOString();
  const { data: shops, error } = await supabase
    .from('shops')
    .select('id,owner_id,name,logo_path,purge_after_at')
    .not('purge_after_at', 'is', null)
    .lte('purge_after_at', nowIso);
  if (error) throw error;

  const list = shops || [];
  console.log(`Found ${list.length} shop(s) eligible for permanent purge.`);

  let purged = 0;
  for (const shop of list) {
    console.log(
      `[PURGE] shop=${shop.id} owner=${shop.owner_id} name="${shop.name}" purge_after_at=${shop.purge_after_at}`,
    );
    if (!apply) continue;

    try {
      // 1. Collect garment & garment_types media paths.
      const [{ data: garments }, { data: garmentTypes }] = await Promise.all([
        supabase
          .from('garments')
          .select('cloth_photo_path,sample_photo_path,design_photo_path')
          .eq('shop_id', shop.id),
        supabase
          .from('garment_types')
          .select('sample_image_path')
          .eq('shop_id', shop.id),
      ]);

      const mediaPaths = [];
      for (const g of garments || []) {
        if (g.cloth_photo_path) mediaPaths.push(g.cloth_photo_path);
        if (g.sample_photo_path) mediaPaths.push(g.sample_photo_path);
        if (g.design_photo_path) mediaPaths.push(g.design_photo_path);
      }
      for (const gt of garmentTypes || []) {
        if (gt.sample_image_path) mediaPaths.push(gt.sample_image_path);
      }

      if (mediaPaths.length > 0) {
        const { error: rmErr } = await supabase.storage.from(PHOTO_BUCKET).remove(mediaPaths);
        if (rmErr) console.warn(`  -> media cleanup warning (${shop.id}):`, rmErr.message);
      }

      // 2. Remove shop logo if set.
      if (shop.logo_path) {
        const { error: logoErr } = await supabase.storage.from(PROFILE_BUCKET).remove([shop.logo_path]);
        if (logoErr) console.warn(`  -> logo cleanup warning (${shop.id}):`, logoErr.message);
      }

      // 3. Delete shop row (FK ON DELETE CASCADE clears all v3 tenant tables).
      const { error: delShopErr } = await supabase
        .from('shops')
        .delete()
        .eq('id', shop.id);
      if (delShopErr) throw delShopErr;

      // 4. Delete Supabase Auth user.
      const { error: delUserErr } = await supabase.auth.admin.deleteUser(shop.owner_id);
      if (delUserErr && !/not found/i.test(delUserErr.message || '')) {
        throw delUserErr;
      }

      purged += 1;
      console.log('  -> purged successfully.');
    } catch (err) {
      console.error(`  -> FAILED to purge shop=${shop.id}:`, err.message);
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
