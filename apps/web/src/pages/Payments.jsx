import { useEffect, useState, useCallback } from 'react';
import { MdChat, MdClose } from 'react-icons/md';
import { api } from '../services/api';
import { formatOrderCode, paiseToRupees, rupeesToPaise, unwrapData } from '../utils/v3Formatters';
import { formatCurrency } from '../utils/formatters';
import Modal from '../components/common/Modal';

const todayIsoIst = () =>
  new Date(Date.now() + 5.5 * 60 * 60 * 1000).toISOString().slice(0, 10);

const formatIndianDate = (iso) => {
  if (!iso || iso.length < 10) return iso || '';
  const [y, m, d] = iso.slice(0, 10).split('-');
  return `${d}/${m}/${y}`;
};

/**
 * Money page aligned to apps/mobile KhataScreen and build document Section 5.7:
 * - To collect: pending balances with Collect (pre-filled, blocks overpayment) & Remind (WhatsApp).
 * - History: every payment & refund grouped by day with daily total (excludes deleted orders).
 * - Summary: collected today, this week, and this month.
 */
export const Payments = () => {
  const [activeTab, setActiveTab] = useState('collect'); // 'collect' | 'history' | 'summary'
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const [toCollect, setToCollect] = useState([]);
  const [historyByDay, setHistoryByDay] = useState([]);
  const [summary, setSummary] = useState({ today: 0, week: 0, month: 0 });

  const [selected, setSelected] = useState(null);
  const [amount, setAmount] = useState('');
  const [method, setMethod] = useState('cash');
  const [saving, setSaving] = useState(false);
  const [modalError, setModalError] = useState('');

  const loadData = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const [ordersRes, balancesRes, customersRes, paymentsRes] = await Promise.all([
        api.get('/orders?limit=500'),
        api.get('/balances?limit=200').catch(() => ({ data: { balances: [] } })),
        api.get('/customers?limit=500').catch(() => ({ data: { customers: [] } })),
        api.get('/payments').catch(() => ({ data: { payments: [] } })),
      ]);

      const activeOrders = (unwrapData(ordersRes)?.orders || []).filter((o) => !o.deleted_at);
      const ordersById = new Map(activeOrders.map((o) => [o.id, o]));
      const customersById = new Map((unwrapData(customersRes)?.customers || []).map((c) => [c.id, c]));

      const collectRows = (unwrapData(balancesRes)?.balances || [])
        .map((b) => {
          const order = ordersById.get(b.order_id);
          if (!order || order.cancelled_at) return null;
          const balancePaise = Math.max(0, Number(b.balance_paise || 0));
          if (balancePaise <= 0) return null;
          const customer = customersById.get(order.customer_id);
          return {
            orderId: b.order_id,
            orderNumber: order.order_code || formatOrderCode(order.order_no),
            customerName: customer?.name || 'Customer',
            phone: customer?.phone || '',
            balancePaise,
          };
        })
        .filter(Boolean);
      setToCollect(collectRows);

      // History grouped by IST day (excludes deleted orders)
      const nowIst = new Date(Date.now() + 5.5 * 60 * 60 * 1000);
      const todayIso = nowIst.toISOString().slice(0, 10);
      const dayOfWeek = nowIst.getUTCDay() === 0 ? 7 : nowIst.getUTCDay();
      const weekStart = new Date(nowIst.getTime() - (dayOfWeek - 1) * 86400000)
        .toISOString()
        .slice(0, 10);
      const monthPrefix = todayIso.slice(0, 7);

      const groups = new Map();
      let todayPaise = 0;
      let weekPaise = 0;
      let monthPaise = 0;

      // Never hide received cash: keep payments from deleted/cancelled orders visible and tagged.
      for (const p of unwrapData(paymentsRes)?.payments || []) {
        const order = ordersById.get(p.order_id);
        const customer = order ? customersById.get(order.customer_id) : null;
        const isDeletedOrder = Boolean(p.order_deleted || !order);
        const isCancelledOrder = Boolean(p.order_cancelled || order?.cancelled_at);
        const dayIso = String(p.paid_at || todayIso).slice(0, 10);
        const amt = Number(p.amount_paise || 0);
        const isRefund = String(p.kind || '').toLowerCase() === 'refund';
        const signed = isRefund ? -amt : amt;

        if (!groups.has(dayIso)) groups.set(dayIso, { dayIso, totalPaise: 0, items: [] });
        const grp = groups.get(dayIso);
        grp.totalPaise += signed;
        grp.items.push({
          ...p,
          isRefund,
          isDeletedOrder,
          isCancelledOrder,
          cancelResolution: p.cancel_resolution || order?.cancel_resolution || null,
          customerName: customer?.name || (isDeletedOrder ? 'Deleted order' : 'Customer'),
          orderNumber: p.order_code || order?.order_code || (order ? formatOrderCode(order.order_no) : 'Order'),
        });

        if (dayIso === todayIso) todayPaise += signed;
        if (dayIso >= weekStart) weekPaise += signed;
        if (dayIso.startsWith(monthPrefix)) monthPaise += signed;
      }

      const sortedGroups = Array.from(groups.values()).sort((a, b) =>
        b.dayIso.localeCompare(a.dayIso),
      );
      setHistoryByDay(sortedGroups);
      setSummary({
        today: paiseToRupees(todayPaise),
        week: paiseToRupees(weekPaise),
        month: paiseToRupees(monthPaise),
      });
    } catch (err) {
      setError(err?.message || 'Failed to load money data');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    loadData();
  }, [loadData]);

  const openCollect = (row) => {
    setSelected(row);
    const rupees = paiseToRupees(row.balancePaise);
    setAmount(row.balancePaise % 100 === 0 ? String(rupees) : rupees.toFixed(2));
    setMethod('cash');
    setModalError('');
  };

  const handleCollect = async (e) => {
    e.preventDefault();
    if (!selected) return;
    const paise = rupeesToPaise(Number(amount));
    if (paise <= 0) {
      setModalError('Enter an amount above 0');
      return;
    }
    if (paise > selected.balancePaise) {
      setModalError('Amount cannot be more than balance');
      return;
    }
    setSaving(true);
    setModalError('');
    try {
      await api.post(`/orders/${selected.orderId}/payments`, {
        amountPaise: paise,
        kind: 'payment',
        method,
        idempotencyKey: crypto.randomUUID(),
      });
      setSelected(null);
      await loadData();
    } catch (err) {
      setModalError(err?.message || 'Could not record payment');
    } finally {
      setSaving(false);
    }
  };

  const handleRemind = (row) => {
    const digits = String(row.phone || '').replace(/\D/g, '');
    if (digits.length < 10) return;
    const full = digits.length === 10 ? `91${digits}` : digits;
    const text = `Namaste ${row.customerName}, pending balance for ${row.orderNumber} is ${formatCurrency(paiseToRupees(row.balancePaise))}. Thank you!`;
    window.open(`https://wa.me/${full}?text=${encodeURIComponent(text)}`, '_blank', 'noopener,noreferrer');
  };

  return (
    <div className="p-4 md:p-6 max-w-5xl mx-auto space-y-5">
      <div>
        <h1 className="text-2xl font-bold text-text-main">Money</h1>
        <p className="text-sm text-text-muted">Pending balances, payment history, and collection summary.</p>
      </div>

      <div className="flex gap-2 border-b border-border-subtle pb-2">
        {[
          { key: 'collect', label: 'To collect' },
          { key: 'history', label: 'History' },
          { key: 'summary', label: 'Summary' },
        ].map((tab) => (
          <button
            key={tab.key}
            type="button"
            onClick={() => setActiveTab(tab.key)}
            className={`px-4 py-2 rounded-lg text-sm font-semibold cursor-pointer ${
              activeTab === tab.key
                ? 'bg-color-accent-purple text-text-inverse'
                : 'text-text-muted hover:text-text-main'
            }`}
          >
            {tab.label}
          </button>
        ))}
      </div>

      {error && (
        <div className="p-3 rounded-xl border border-color-accent-pink text-color-accent-pink text-sm">
          {error}
        </div>
      )}

      {loading ? (
        <div className="p-10 text-center text-sm text-text-muted">Loading...</div>
      ) : activeTab === 'collect' ? (
        toCollect.length === 0 ? (
          <div className="p-8 rounded-xl border border-border-subtle bg-bg-secondary text-center text-sm text-text-muted">
            All caught up. No pending balances.
          </div>
        ) : (
          <div className="space-y-2.5">
            {toCollect.map((row) => (
              <div
                key={row.orderId}
                className="flex flex-wrap items-center justify-between gap-3 p-4 rounded-xl border border-border-subtle bg-bg-secondary"
              >
                <div>
                  <p className="font-semibold text-text-main">{row.customerName}</p>
                  <p className="text-sm text-text-muted">{row.orderNumber}</p>
                </div>
                <div className="flex items-center gap-2.5">
                  <span className="font-semibold tabular-nums text-color-accent-pink">
                    {formatCurrency(paiseToRupees(row.balancePaise))}
                  </span>
                  {row.phone && (
                    <button
                      type="button"
                      onClick={() => handleRemind(row)}
                      className="inline-flex items-center gap-1 px-3 py-2 rounded-lg border border-border-subtle text-text-main text-sm cursor-pointer"
                    >
                      <MdChat className="w-4 h-4" /> Remind
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => openCollect(row)}
                    className="px-4 py-2 rounded-lg bg-color-accent-purple text-text-inverse text-sm font-semibold cursor-pointer"
                  >
                    Collect
                  </button>
                </div>
              </div>
            ))}
          </div>
        )
      ) : activeTab === 'history' ? (
        historyByDay.length === 0 ? (
          <div className="p-8 rounded-xl border border-border-subtle bg-bg-secondary text-center text-sm text-text-muted">
            No payments recorded yet.
          </div>
        ) : (
          <div className="space-y-5">
            {historyByDay.map((group) => (
              <div key={group.dayIso} className="space-y-2">
                <div className="flex items-center justify-between">
                  <h2 className="text-base font-semibold text-text-main">
                    {formatIndianDate(group.dayIso)}
                  </h2>
                  <span className="font-semibold tabular-nums text-color-accent-emerald">
                    {formatCurrency(paiseToRupees(group.totalPaise))}
                  </span>
                </div>
                {group.items.map((p) => (
                  <div
                    key={p.id}
                    className="flex items-center justify-between p-3.5 rounded-xl border border-border-subtle bg-bg-secondary"
                  >
                    <div>
                      <div className="flex items-center gap-2 flex-wrap">
                        <p className="font-medium text-text-main">{p.customerName}</p>
                        {p.isDeletedOrder && (
                          <span className="px-1.5 py-0.5 text-[10px] font-semibold rounded bg-color-accent-pink/15 text-color-accent-pink">
                            Deleted order
                          </span>
                        )}
                        {!p.isDeletedOrder && p.isCancelledOrder && (
                          <span className="px-1.5 py-0.5 text-[10px] font-semibold rounded bg-color-accent-amber/15 text-color-accent-amber">
                            Cancelled{p.cancelResolution ? ` (${p.cancelResolution})` : ''}
                          </span>
                        )}
                      </div>
                      <p className="text-sm text-text-muted">
                        {String(p.method || 'cash').toUpperCase()} • {p.orderNumber}
                      </p>
                    </div>
                    <span
                      className={`font-semibold tabular-nums ${
                        p.isRefund ? 'text-color-accent-pink' : 'text-color-accent-emerald'
                      }`}
                    >
                      {p.isRefund ? '-' : '+'}
                      {formatCurrency(paiseToRupees(p.amount_paise))}
                    </span>
                  </div>
                ))}
              </div>
            ))}
          </div>
        )
      ) : (
        <div className="space-y-2.5">
          {[
            { label: 'Collected today', value: summary.today },
            { label: 'Collected this week', value: summary.week },
            { label: 'Collected this month', value: summary.month },
          ].map((row) => (
            <div
              key={row.label}
              className="flex items-center justify-between p-4 rounded-xl border border-border-subtle bg-bg-secondary"
            >
              <span className="text-text-main font-medium">{row.label}</span>
              <span className="text-lg font-bold tabular-nums text-color-accent-emerald">
                {formatCurrency(row.value)}
              </span>
            </div>
          ))}
        </div>
      )}

      <Modal
        isOpen={Boolean(selected)}
        onClose={() => { if (!saving) setSelected(null); }}
        title={selected ? `Collect from ${selected.customerName}` : 'Collect'}
      >
        {selected && (
          <form onSubmit={handleCollect} className="space-y-4">
            <p className="text-sm text-text-muted">
              Balance: {formatCurrency(paiseToRupees(selected.balancePaise))}
            </p>
            <div>
              <label className="block text-sm font-medium text-text-main mb-1">Amount (₹)</label>
              <input
                type="number"
                step="0.01"
                value={amount}
                onChange={(e) => setAmount(e.target.value)}
                className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
              />
              {modalError && <p className="mt-1 text-sm text-color-accent-pink">{modalError}</p>}
            </div>
            <div className="flex gap-2">
              {['cash', 'upi'].map((m) => (
                <button
                  key={m}
                  type="button"
                  onClick={() => setMethod(m)}
                  className={`flex-1 py-2.5 rounded-xl border font-semibold cursor-pointer ${
                    method === m
                      ? 'bg-color-accent-purple text-text-inverse border-color-accent-purple'
                      : 'border-border-subtle text-text-main'
                  }`}
                >
                  {m === 'cash' ? 'Cash' : 'UPI'}
                </button>
              ))}
            </div>
            <button
              type="submit"
              disabled={saving}
              className="w-full py-2.5 rounded-xl bg-color-accent-purple text-text-inverse font-semibold cursor-pointer disabled:opacity-60"
            >
              {saving ? 'Saving...' : 'Record payment'}
            </button>
          </form>
        )}
      </Modal>
    </div>
  );
};

export default Payments;
