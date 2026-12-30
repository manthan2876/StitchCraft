import { getClient, getShop } from './_common.js';
import { apiError } from '../../config/validation.js';

export const getDashboardSummary = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);

  const [
    ordersCountRes,
    cancelledOrdersRes,
    garmentsRes,
    balancesRes,
    paymentsRes,
    customersCountRes,
  ] = await Promise.all([
    client
      .from('orders')
      .select('id', { count: 'exact', head: true })
      .eq('shop_id', shop.id)
      .is('deleted_at', null)
      .is('cancelled_at', null),
    client
      .from('orders')
      .select('id', { count: 'exact', head: true })
      .eq('shop_id', shop.id)
      .is('deleted_at', null)
      .not('cancelled_at', 'is', null),
    client
      .from('garments')
      .select('status')
      .eq('shop_id', shop.id)
      .is('deleted_at', null),
    client
      .from('order_balances')
      .select('total_paise,paid_paise,balance_paise')
      .eq('shop_id', shop.id),
    client
      .from('payments')
      .select('kind,amount_paise')
      .eq('shop_id', shop.id),
    client
      .from('customers')
      .select('id', { count: 'exact', head: true })
      .eq('shop_id', shop.id)
      .is('deleted_at', null),
  ]);

  const firstError =
    ordersCountRes.error ||
    cancelledOrdersRes.error ||
    garmentsRes.error ||
    balancesRes.error ||
    paymentsRes.error ||
    customersCountRes.error;
  if (firstError) {
    throw apiError('DASHBOARD_SUMMARY_FAILED', firstError.message, { status: 500 });
  }

  const garmentsByStatus = { pending: 0, stitching: 0, ready: 0, delivered: 0, cancelled: 0 };
  for (const g of garmentsRes.data || []) {
    if (garmentsByStatus[g.status] !== undefined) {
      garmentsByStatus[g.status] += 1;
    }
  }

  const totalPendingBalancePaise = (balancesRes.data || []).reduce(
    (sum, b) => sum + Math.max(0, Number(b.balance_paise || 0)),
    0,
  );
  const netCollectedPaise = (paymentsRes.data || []).reduce(
    (sum, p) => sum + (p.kind === 'refund' ? -Number(p.amount_paise || 0) : Number(p.amount_paise || 0)),
    0,
  );

  return res.json({
    data: {
      activeOrdersCount: ordersCountRes.count ?? 0,
      cancelledOrdersCount: cancelledOrdersRes.count ?? 0,
      customersCount: customersCountRes.count ?? 0,
      garmentsByStatus,
      totalPendingBalancePaise,
      netCollectedPaise,
      generatedAt: new Date().toISOString(),
    },
    requestId: req.requestId,
  });
};

export default { getDashboardSummary };
