/* src/features/dashboard/hooks/useDashboard.js */
import React, { useState, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { useLanguage } from '../../../context/LanguageContext';
import { api } from '../../../services/api';
import { normalizeOrder, paiseToRupees, unwrapData } from '../../../services/v1Adapters';
import {
  buildLast7DaysSeries,
  buildLast7DaysIncomeSeries,
  parseOrderDateLocal,
  toLocalDateKey,
} from '../../../utils/dashboardChart';

export const useDashboard = () => {
  const navigate = useNavigate();
  const { t } = useLanguage();

  const [settings] = useState(() => {
    const saved = localStorage.getItem('stitchcraft_settings');
    const defaultSettings = {
      showStatsCards: true,
      showRecentOrders: true,
      showWeeklyStitching: true,
      showCalendar: true,
      showReminders: true,
    };
    if (!saved) return defaultSettings;
    try {
      const parsed = JSON.parse(saved);
      return { ...defaultSettings, ...parsed };
    } catch (e) {
      return defaultSettings;
    }
  });

  const tf = (key, fallback) => {
    const val = t(key);
    return val === key ? fallback : val;
  };

  const [stats, setStats] = useState({
    todayDelivery: 0,
    lateDelivery: 0,
    incomingOrders: 0,
    totalCustomers: 0,
    totalRevenue: 0,
    recentOrders: [],
    reminders: [],
    dailyStitching: [0, 0, 0, 0, 0, 0, 0],
    dailyIncome: [0, 0, 0, 0, 0, 0, 0],
    dailyStitchingLabels: buildLast7DaysSeries([]).labels,
  });

  const [loading, setLoading] = useState(true);
  // Default active point is today (index 6 in the rolling last-7-days window)
  const [activeDayIdx, setActiveDayIdx] = useState(6);

  const [selectedRange, setSelectedRange] = useState({ start: null, end: null });
  const [calendarMonth, setCalendarMonth] = useState(() => {
    const now = new Date();
    return ['January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'][now.getMonth()];
  });
  const [calendarYear, setCalendarYear] = useState(() => new Date().getFullYear());
  const [fabOpen, setFabOpen] = useState(false);

  const monthsList = React.useMemo(() => [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ], []);

  const fetchStats = async () => {
    try {
      const today = new Date();
      const sevenDaysAgo = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 6);
      const fromKey = `${sevenDaysAgo.getFullYear()}-${String(sevenDaysAgo.getMonth() + 1).padStart(2, '0')}-${String(sevenDaysAgo.getDate()).padStart(2, '0')}`;

      const [todayRes, customersRes, ordersRes, balancesRes, garmentsRes, paymentsRes] = await Promise.all([
        api.get('/today'),
        api.get('/customers'),
        api.get('/orders'),
        api.get('/balances').catch(() => ({ data: { balances: [] } })),
        api.get('/garments?limit=200').catch(() => ({ data: { garments: [] } })),
        api.get(`/payments?from=${encodeURIComponent(fromKey)}`).catch(() => ({ data: { payments: [] } })),
      ]);
      const todayData = unwrapData(todayRes) || {};
      const customersData = unwrapData(customersRes)?.customers || [];
      const ordersData = unwrapData(ordersRes)?.orders || [];
      const balancesData = unwrapData(balancesRes)?.balances || [];
      const garmentsData = unwrapData(garmentsRes)?.garments || [];
      const paymentsData = unwrapData(paymentsRes)?.payments || [];
      const customersById = new Map(customersData.map((c) => [c.id, c]));
      const garmentsByOrder = new Map();
      for (const g of garmentsData) {
        if (!garmentsByOrder.has(g.order_id)) garmentsByOrder.set(g.order_id, []);
        garmentsByOrder.get(g.order_id).push(g);
      }
      const balanceByOrder = new Map(balancesData.map((b) => [b.order_id, Number(b.balance_paise || 0)]));
      const totalRevenuePaise = balancesData.reduce((sum, b) => sum + Number(b.paid_paise || 0), 0);
      const recentOrders = ordersData.slice(0, 10).map((o) =>
        normalizeOrder(o, {
          customer: customersById.get(o.customer_id) || null,
          garments: garmentsByOrder.get(o.id) || [],
          balancePaise: balanceByOrder.get(o.id),
        })
      );

      // Compute rolling last 7 days completed work value & net income (in INR), oldest -> today
      // Only count garments marked Ready or Delivered on active (non-deleted) orders
      const now = new Date();
      const activeOrderIds = new Set(ordersData.map((o) => o.id));
      const activeGarmentsData = garmentsData.filter((g) => activeOrderIds.has(g.order_id));
      const activePaymentsData = paymentsData.filter((p) => activeOrderIds.has(p.order_id));
      const { values: dailyStitching, labels: dailyStitchingLabels } =
        buildLast7DaysSeries(ordersData, now, activeGarmentsData);
      const dailyIncome = buildLast7DaysIncomeSeries(activePaymentsData, now);

      const formatReminder = (garment, bucket) => {
        const order = ordersData.find((o) => o.id === garment.order_id);
        const customer = order ? customersById.get(order.customer_id) : null;
        const resolvedTag = order?.tag_no ?? garment.tag_no;
        const tag = resolvedTag ? `#${resolvedTag}` : '';
        const type = garment.garment_type || 'Garment';
        const name = customer?.name || 'Customer';
        const prefix =
          bucket === 'late'
            ? tf('lateReminderPrefix', 'Late')
            : bucket === 'today'
              ? tf('today', 'Today')
              : tf('tomorrowReminderPrefix', 'Tomorrow');
        return {
          _id: `${bucket}-${garment.order_id || garment.id}`,
          orderId: garment.order_id,
          isLate: bucket === 'late',
          isToday: bucket === 'today',
          message: `${prefix}: ${type} ${tag} — ${name}`.replace(/\s+/g, ' ').trim(),
          createdAt: garment.due_date || garment.updated_at || garment.created_at,
        };
      };

      const dedupeByOrder = (list) => {
        const seen = new Set();
        return list.filter((g) => {
          const key = g.order_id || g.id;
          if (seen.has(key)) return false;
          seen.add(key);
          return true;
        });
      };

      const lateGarments = (todayData.late || []).filter((g) => activeOrderIds.has(g.order_id));
      const todayGarments = (todayData.today || []).filter((g) => activeOrderIds.has(g.order_id));
      const tomorrowGarments = (todayData.tomorrow || []).filter((g) => activeOrderIds.has(g.order_id));

      const todayOrderCount = new Set(todayGarments.map((g) => g.order_id)).size;
      const lateOrderCount = new Set(lateGarments.map((g) => g.order_id)).size;

      const reminders = [
        ...dedupeByOrder(lateGarments).map((g) => formatReminder(g, 'late')),
        ...dedupeByOrder(todayGarments).map((g) => formatReminder(g, 'today')),
        ...dedupeByOrder(tomorrowGarments).map((g) => formatReminder(g, 'tomorrow')),
      ];

      const todayKey = toLocalDateKey(now);
      const newOrdersTodayCount = ordersData.filter((o) => {
        if (o.cancelled_at) return false;
        const orderDate = parseOrderDateLocal(o.ordered_on || o.created_at);
        return orderDate && toLocalDateKey(orderDate) === todayKey;
      }).length;

      setStats({
        todayDelivery: todayOrderCount,
        lateDelivery: lateOrderCount,
        incomingOrders: newOrdersTodayCount,
        totalCustomers: customersData.length,
        totalRevenue: paiseToRupees(totalRevenuePaise),
        recentOrders,
        reminders,
        dailyStitching,
        dailyIncome,
        dailyStitchingLabels,
      });
    } catch (err) {
      console.error('Failed to fetch dashboard stats:', err);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchStats();
  }, []);

  const updateOrderStatus = async (orderId, newStatus) => {
    try {
      const target = stats.recentOrders.find(o => o._id === orderId);
      const garments = target?.garments || [];
      if (garments.length === 0) return;
      const v1Status = String(newStatus).toLowerCase();
      await Promise.all(
        garments.map((g) =>
          api.patch(`/garments/${g.id}`, {
            status: v1Status,
            version: g.version,
          }),
        ),
      );
      await fetchStats();
    } catch (err) {
      console.error('Failed to update status:', err);
    }
  };

  const handlePrevMonth = () => {
    let idx = monthsList.indexOf(calendarMonth) - 1;
    if (idx < 0) {
      idx = 11;
      setCalendarYear(y => y - 1);
    }
    setCalendarMonth(monthsList[idx]);
    setSelectedRange({ start: null, end: null });
  };

  const handleNextMonth = () => {
    let idx = monthsList.indexOf(calendarMonth) + 1;
    if (idx > 11) {
      idx = 0;
      setCalendarYear(y => y + 1);
    }
    setCalendarMonth(monthsList[idx]);
    setSelectedRange({ start: null, end: null });
  };

  const handlePrevYear = () => {
    setCalendarYear(y => y - 1);
    setSelectedRange({ start: null, end: null });
  };

  const handleNextYear = () => {
    setCalendarYear(y => y + 1);
    setSelectedRange({ start: null, end: null });
  };

  const handleDayClick = (day) => {
    // getDaysInMonth calculation inside helper
    const idx = monthsList.indexOf(calendarMonth);
    const daysInMonth = new Date(calendarYear, idx + 1, 0).getDate();

    if (day < 1 || day > daysInMonth) return;
    if (!selectedRange.start || (selectedRange.start && selectedRange.end)) {
      setSelectedRange({ start: day, end: null });
    } else {
      const end = day;
      const start = selectedRange.start;
      setSelectedRange(end < start ? { start: end, end: start } : { start, end });
    }
  };

  const filteredOrders = React.useMemo(() => {
    if (!selectedRange.start || !selectedRange.end) return stats.recentOrders;
    const mIdx = monthsList.indexOf(calendarMonth);
    const startDate = new Date(calendarYear, mIdx, selectedRange.start);
    const endDate = new Date(calendarYear, mIdx, selectedRange.end, 23, 59, 59);
    return stats.recentOrders.filter(o => {
      const d = new Date(o.deliveryDate);
      return d >= startDate && d <= endDate;
    });
  }, [stats.recentOrders, selectedRange, calendarMonth, calendarYear, monthsList]);

  return {
    navigate,
    t,
    settings,
    tf,
    stats,
    loading,
    activeDayIdx,
    setActiveDayIdx,
    selectedRange,
    setSelectedRange,
    calendarMonth,
    calendarYear,
    fabOpen,
    setFabOpen,
    updateOrderStatus,
    handlePrevMonth,
    handleNextMonth,
    handlePrevYear,
    handleNextYear,
    handleDayClick,
    filteredOrders,
  };
};

export default useDashboard;
