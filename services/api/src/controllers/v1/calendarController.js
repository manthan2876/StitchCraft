import { getClient, getShop } from './_common.js';

const todayIsoInIst = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Kolkata' });

const isDate = (value) => /^\d{4}-\d{2}-\d{2}$/.test(String(value || ''));

const openGarmentQuery = (client, shopId) =>
  client.from('garments').select('*').eq('shop_id', shopId).is('deleted_at', null).in('status', ['pending', 'stitching']);

export const getToday = async (req, res) => {
  const client = getClient(req);
  const shop = await getShop(client);
  const today = todayIsoInIst();
  const tomorrow = new Date(`${today}T00:00:00Z`);
  tomorrow.setDate(tomorrow.getDate() + 1);
  const tomorrowIso = tomorrow.toISOString().slice(0, 10);

  const [pendingLate, stitchingLate, todayRows, tomorrowRows] = await Promise.all([
    client.from('garments').select('*').eq('shop_id', shop.id).is('deleted_at', null).eq('status', 'pending').lt('due_date', today).order('due_date'),
    client.from('garments').select('*').eq('shop_id', shop.id).is('deleted_at', null).eq('status', 'stitching').lt('due_date', today).order('due_date'),
    openGarmentQuery(client, shop.id).eq('due_date', today).order('due_date'),
    openGarmentQuery(client, shop.id).eq('due_date', tomorrowIso).order('due_date'),
  ]);
  if (pendingLate.error || stitchingLate.error || todayRows.error || tomorrowRows.error) {
    const error = pendingLate.error || stitchingLate.error || todayRows.error || tomorrowRows.error;
    throw error;
  }

  return res.json({
    data: { late: [...(pendingLate.data || []), ...(stitchingLate.data || [])], today: todayRows.data || [], tomorrow: tomorrowRows.data || [] },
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