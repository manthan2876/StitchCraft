import { useEffect, useState, useCallback } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { MdSchedule, MdToday, MdTaskAlt, MdAccountBalanceWallet, MdAdd } from 'react-icons/md';
import { api } from '../services/api';
import { paiseToRupees, unwrapData } from '../services/v1Adapters';
import { formatCurrency } from '../utils/formatters';

const todayIsoIst = () =>
  new Date(Date.now() + 5.5 * 60 * 60 * 1000).toISOString().slice(0, 10);

const formatIndianDate = (iso) => {
  if (!iso || iso.length < 10) return iso || '';
  const [y, m, d] = iso.slice(0, 10).split('-');
  return `${d}/${m}/${y}`;
};

const nextStep = (status) => {
  const s = String(status || 'pending').toLowerCase();
  if (s === 'pending') return { next: 'stitching', label: 'Start stitching' };
  if (s === 'stitching') return { next: 'ready', label: 'Mark ready' };
  if (s === 'ready') return { next: 'delivered', label: 'Mark delivered' };
  return null;
};

/**
 * Home dashboard aligned to apps/mobile DashboardScreen and build document Section 5.2:
 * - Three counts: Late, Due today, Ready to hand over.
 * - One line for money to collect.
 * - Late & today's garments with one next-step button each.
 * - Next 7 days capacity strip (days >= capacity marked "Full").
 * - No charts on Home.
 */
export const Dashboard = () => {
  const navigate = useNavigate();
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [shopName, setShopName] = useState('StitchCraft');
  const [dailyCapacity, setDailyCapacity] = useState(3);
  const [garments, setGarments] = useState([]);
  const [customersById, setCustomersById] = useState(new Map());
  const [ordersById, setOrdersById] = useState(new Map());
  const [moneyToCollectPaise, setMoneyToCollectPaise] = useState(0);
  const [advancingId, setAdvancingId] = useState(null);
  const [renderNow] = useState(() => Date.now());

  const loadData = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const [meRes, garmentsRes, ordersRes, customersRes, summaryRes] = await Promise.all([
        api.get('/me').catch(() => null),
        api.get('/garments?limit=500'),
        api.get('/orders?limit=500').catch(() => ({ data: { orders: [] } })),
        api.get('/customers?limit=500').catch(() => ({ data: { customers: [] } })),
        api.get('/dashboard/summary').catch(() => null),
      ]);

      const meData = unwrapData(meRes);
      if (meData?.shop) {
        setShopName(meData.shop.name || 'StitchCraft');
        setDailyCapacity(Math.max(1, Number(meData.shop.daily_capacity || 3)));
      }

      const activeOrders = (unwrapData(ordersRes)?.orders || []).filter(
        (o) => !o.deleted_at && !o.cancelled_at,
      );
      const oMap = new Map(activeOrders.map((o) => [o.id, o]));
      setOrdersById(oMap);

      const gRows = (unwrapData(garmentsRes)?.garments || []).filter(
        (g) =>
          !g.deleted_at &&
          oMap.has(g.order_id) &&
          !['delivered', 'cancelled'].includes(String(g.status || '').toLowerCase()),
      );
      setGarments(gRows);

      const cMap = new Map((unwrapData(customersRes)?.customers || []).map((c) => [c.id, c]));
      setCustomersById(cMap);

      const summaryData = unwrapData(summaryRes);
      setMoneyToCollectPaise(Math.max(0, Number(summaryData?.totalPendingBalancePaise || 0)));
    } catch (err) {
      setError(err?.message || 'Could not load dashboard');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    loadData();
  }, [loadData]);

  const handleAdvance = async (garment) => {
    const step = nextStep(garment.status);
    if (!step || advancingId === garment.id) return;
    setAdvancingId(garment.id);
    try {
      await api.patch(`/garments/${garment.id}`, {
        version: garment.version,
        status: step.next,
      });
      await loadData();
    } catch (err) {
      setError(err?.message || 'Could not update garment status');
    } finally {
      setAdvancingId(null);
    }
  };

  const todayIso = todayIsoIst();
  let lateCount = 0;
  let dueTodayCount = 0;
  let readyCount = 0;
  const actionGarments = [];
  const dayCounts = {};

  for (const g of garments) {
    const due = String(g.due_date || '').slice(0, 10);
    const status = String(g.status || 'pending').toLowerCase();
    const isLate = Boolean(due && due < todayIso);
    const isToday = due === todayIso;
    if (status === 'ready') readyCount += 1;
    if (isLate) lateCount += 1;
    if (isToday) dueTodayCount += 1;
    if (isLate || isToday) actionGarments.push({ ...g, isLate });
    if (due) dayCounts[due] = (dayCounts[due] || 0) + 1;
  }

  actionGarments.sort((a, b) => String(a.due_date || '').localeCompare(String(b.due_date || '')));

  const weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  const next7Days = Array.from({ length: 7 }, (_, i) => {
    const dt = new Date(renderNow + (5.5 * 60 + i * 24 * 60) * 60 * 1000);
    const iso = dt.toISOString().slice(0, 10);
    const count = dayCounts[iso] || 0;
    return {
      iso,
      label: i === 0 ? 'Today' : `${weekdays[dt.getUTCDay()]} ${dt.getUTCDate()}`,
      count,
      isFull: count >= dailyCapacity,
    };
  });

  return (
    <div className="p-4 md:p-6 max-w-5xl mx-auto space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-text-main">{shopName}</h1>
          <p className="text-sm text-text-muted">Today&apos;s work, due dates, and money to collect.</p>
        </div>
        <Link
          to="/new-order"
          className="inline-flex items-center gap-2 px-4 py-2.5 rounded-xl bg-color-accent-purple text-text-inverse font-semibold"
        >
          <MdAdd className="w-5 h-5" />
          New order
        </Link>
      </div>

      {error && (
        <div className="p-3 rounded-xl border border-color-accent-pink text-color-accent-pink text-sm">
          {error}
        </div>
      )}

      {/* Three counts: Late, Due today, Ready */}
      <div className="grid grid-cols-3 gap-3">
        <button
          type="button"
          onClick={() => navigate('/orders?due=late')}
          className="text-left p-4 rounded-xl border border-border-subtle bg-bg-secondary hover:bg-bg-card-hover cursor-pointer"
        >
          <div className="flex items-center gap-1.5 text-sm text-color-accent-pink">
            <MdSchedule className="w-4 h-4" />
            <span>Late</span>
          </div>
          <p className="mt-2 text-2xl font-bold text-color-accent-pink">{loading ? '—' : lateCount}</p>
        </button>

        <button
          type="button"
          onClick={() => navigate('/orders?due=today')}
          className="text-left p-4 rounded-xl border border-border-subtle bg-bg-secondary hover:bg-bg-card-hover cursor-pointer"
        >
          <div className="flex items-center gap-1.5 text-sm text-color-accent-amber">
            <MdToday className="w-4 h-4" />
            <span>Due today</span>
          </div>
          <p className="mt-2 text-2xl font-bold text-color-accent-amber">{loading ? '—' : dueTodayCount}</p>
        </button>

        <button
          type="button"
          onClick={() => navigate('/orders?status=ready')}
          className="text-left p-4 rounded-xl border border-border-subtle bg-bg-secondary hover:bg-bg-card-hover cursor-pointer"
        >
          <div className="flex items-center gap-1.5 text-sm text-color-accent-emerald">
            <MdTaskAlt className="w-4 h-4" />
            <span>Ready</span>
          </div>
          <p className="mt-2 text-2xl font-bold text-color-accent-emerald">{loading ? '—' : readyCount}</p>
        </button>
      </div>

      {/* One line for money to collect */}
      <Link
        to="/payments"
        className="flex items-center justify-between p-4 rounded-xl border border-border-subtle bg-bg-secondary hover:bg-bg-card-hover"
      >
        <div className="flex items-center gap-2.5 text-text-main">
          <MdAccountBalanceWallet
            className={`w-5 h-5 ${moneyToCollectPaise > 0 ? 'text-color-accent-pink' : 'text-color-accent-emerald'}`}
          />
          <span className="font-medium">Money to collect</span>
        </div>
        <span
          className={`font-semibold tabular-nums ${
            moneyToCollectPaise > 0 ? 'text-color-accent-pink' : 'text-color-accent-emerald'
          }`}
        >
          {formatCurrency(paiseToRupees(moneyToCollectPaise))}
        </span>
      </Link>

      {/* Late & today's garments with one next-step button each */}
      <section className="space-y-3">
        <h2 className="text-lg font-semibold text-text-main">Today &amp; late work</h2>
        {loading ? (
          <p className="text-sm text-text-muted">Loading work...</p>
        ) : actionGarments.length === 0 ? (
          <div className="p-4 rounded-xl border border-border-subtle bg-bg-secondary text-sm text-text-muted">
            No garments due today or late.
          </div>
        ) : (
          <div className="space-y-2.5">
            {actionGarments.map((g) => {
              const order = ordersById.get(g.order_id);
              const customer = order ? customersById.get(order.customer_id) : null;
              const step = nextStep(g.status);
              return (
                <div
                  key={g.id}
                  className="flex flex-wrap items-center justify-between gap-3 p-4 rounded-xl border border-border-subtle bg-bg-secondary"
                >
                  <Link to={`/orders/${g.order_id}`} className="min-w-0 flex-1">
                    <p className="font-semibold text-text-main truncate">
                      {g.garment_type} #{g.tag_no} • {customer?.name || 'Customer'}
                    </p>
                    <p className="text-sm text-text-muted">
                      Due {formatIndianDate(g.due_date)} • {g.isLate ? 'Late' : g.status}
                    </p>
                  </Link>
                  {step && (
                    <button
                      type="button"
                      onClick={() => handleAdvance(g)}
                      className="px-4 py-2 rounded-lg bg-color-accent-purple text-text-inverse text-sm font-semibold cursor-pointer"
                    >
                      {step.label}
                    </button>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </section>

      {/* Next 7 days capacity strip */}
      <section className="space-y-3">
        <h2 className="text-lg font-semibold text-text-main">
          Next 7 days (capacity {dailyCapacity}/day)
        </h2>
        <div className="grid grid-cols-2 sm:grid-cols-4 md:grid-cols-7 gap-2.5">
          {next7Days.map((day) => (
            <div
              key={day.iso}
              className={`p-3 rounded-xl border text-center bg-bg-secondary ${
                day.isFull ? 'border-color-accent-pink' : 'border-border-subtle'
              }`}
            >
              <p className="text-sm text-text-muted">{day.label}</p>
              <p className={`mt-1 text-xl font-bold ${day.isFull ? 'text-color-accent-pink' : 'text-text-main'}`}>
                {day.count}
              </p>
              {day.isFull && (
                <p className="text-sm font-semibold text-color-accent-pink">Full</p>
              )}
            </div>
          ))}
        </div>
      </section>
    </div>
  );
};

export default Dashboard;
