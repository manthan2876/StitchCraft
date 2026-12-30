/**
 * Detects (and optionally repairs) orders whose stored total_paise drifted
 * from the sum of their active garments' price_paise + lining_paise.
 *
 * Usage:
 *   node scripts/reconcile_order_totals.js          # dry run (report only)
 *   node scripts/reconcile_order_totals.js --apply  # recalculate drifted orders
 */
import 'dotenv/config';
import { supabase } from '../src/config/supabase.js';

const apply = process.argv.includes('--apply');

async function main() {
  const { data: orders, error: ordersErr } = await supabase
    .from('orders')
    .select('id,shop_id,order_number,total_paise')
    .is('deleted_at', null);
  if (ordersErr) throw ordersErr;

  let driftedCount = 0;
  let repairedCount = 0;

  for (const order of orders || []) {
    const { data: garments, error: gErr } = await supabase
      .from('garments')
      .select('price_paise,lining_paise,status,deleted_at')
      .eq('shop_id', order.shop_id)
      .eq('order_id', order.id);
    if (gErr) throw gErr;

    const expected = (garments || [])
      .filter((g) => !g.deleted_at && g.status !== 'cancelled')
      .reduce((sum, g) => sum + Number(g.price_paise || 0) + Number(g.lining_paise || 0), 0);

    const actual = Number(order.total_paise || 0);
    if (actual !== expected) {
      driftedCount++;
      console.log(
        `[DRIFT] shop=${order.shop_id} order=${order.order_number || order.id} stored=${actual} expected=${expected} diff=${actual - expected}`,
      );
      if (apply) {
        const { error: rpcErr } = await supabase.rpc('recalc_order_total', {
          p_shop_id: order.shop_id,
          p_order_id: order.id,
        });
        if (rpcErr) {
          console.error(`  -> failed to repair ${order.id}:`, rpcErr.message);
        } else {
          repairedCount++;
        }
      }
    }
  }

  console.log(
    `\nChecked ${(orders || []).length} orders. Drifted: ${driftedCount}.` +
      (apply ? ` Repaired: ${repairedCount}.` : ' (Dry run — pass --apply to fix.)'),
  );
}

main().catch((err) => {
  console.error('Reconciliation failed:', err);
  process.exit(1);
});
