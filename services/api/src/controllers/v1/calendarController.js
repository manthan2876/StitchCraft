import { getClient, getShop } from './_common.js';

const todayIsoInIst = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Kolkata' });

const isDate = (value) => /^\d{4}-\d{2}-\d{2}$/.test(String(value || ''));

const OPEN_STATUSES = ['pending', 'stitching', 'ready'];

const openGarmentQuery = (client, shopId) =>
  client
    .from('garments')
    .select('*')
    .eq('shop_id', shopId)
    .is('deleted_at', null)
    .in('status', OPEN_STATUSES);

export const getToday = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const today = todayIsoInIst();
  const tomorrow = new Date(`${today}T00:00:00Z`);
  tomorrow.setDate(tomorrow.getDate() + 1);
  const tomorrowIso = tomorrow.toISOString().slice(0, 10);

  const [lateRows, todayRows, tomorrowRows, activeOrdersRes] = await Promise.all([
    openGarmentQuery(client, shop.id).lt('due_date', today).order('due_date'),
    openGarmentQuery(client, shop.id).eq('due_date', today).order('due_date'),
    openGarmentQuery(client, shop.id).eq('due_date', tomorrowIso).order('due_date'),
    client.from('orders').select('id').eq('shop_id', shop.id).is('deleted_at', null),
  ]);
  if (lateRows.error || todayRows.error || tomorrowRows.error || activeOrdersRes.error) {
    throw lateRows.error || todayRows.error || tomorrowRows.error || activeOrdersRes.error;
  }

  const activeOrderIds = new Set((activeOrdersRes.data || []).map((o) => o.id));
  const keepActive = (rows) => (rows || []).filter((g) => activeOrderIds.has(g.order_id));

  return res.json({
    data: {
      late: keepActive(lateRows.data),
      today: keepActive(todayRows.data),
      tomorrow: keepActive(tomorrowRows.data),
    },
    requestId: req.requestId,
  });
};

export const getCalendar = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const { from, to } = req.query;
  if (!isDate(from) || !isDate(to) || from > to) {
    return res.status(400).json({ error: { code: 'INVALID_DATE_RANGE', message: 'from and to must be valid dates with from <= to', details: [], requestId: req.requestId } });
  }

  const { data, error } = await client
    .from('garments')
    .select('*')
    .eq('shop_id', shop.id)
    .is('deleted_at', null)
    .gte('due_date', from)
    .lte('due_date', to)
    .order('due_date', { ascending: true })
    .order('seq', { ascending: true });
  if (error) throw error;

  return res.json({ data: { garments: data || [] }, requestId: req.requestId });
};

export default { getToday, getCalendar };