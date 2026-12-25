/* src/features/dashboard/hooks/useDashboard.js */
import React, { useState, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { useLanguage } from '../../../context/LanguageContext';
import { api } from '../../../services/api';
import { normalizeOrder, paiseToRupees, unwrapData } from '../../../services/v1Adapters';

export const useDashboard = () => {
  const navigate = useNavigate();
  const { t } = useLanguage();

  const [settings] = useState(() => {
    const saved = localStorage.getItem('stitchcraft_settings');
    const defaultSettings = {
      showStatsCards: true,
      showRecentOrders: true,
      showWeeklyStitching: true,
      showPerformanceTracking: true,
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
    machinePerformance: []
  });

  const [perfTab, setPerfTab] = useState('Machines');
  const [loading, setLoading] = useState(true);
  const [activeDayIdx, setActiveDayIdx] = useState(() => {
    const d = new Date().getDay();
    return d === 0 ? 6 : d - 1;
  });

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
      const [todayRes, customersRes, ordersRes, balancesRes, garmentsRes] = await Promise.all([
        api.get('/today'),
        api.get('/customers'),
        api.get('/orders'),
        api.get('/balances').catch(() => ({ data: { balances: [] } })),
        api.get('/garments?limit=200').catch(() => ({ data: { garments: [] } })),
      ]);
      const todayData = unwrapData(todayRes) || {};
      const customersData = unwrapData(customersRes)?.customers || [];
      const ordersData = unwrapData(ordersRes)?.orders || [];
      const balancesData = unwrapData(balancesRes)?.balances || [];
      const garmentsData = unwrapData(garmentsRes)?.garments || [];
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

      // Compute Mon-Sun daily order value (in INR) for the current week
      const dailyStitching = [0, 0, 0, 0, 0, 0, 0];
      const now = new Date();
      const dayOfWeek = now.getDay(); // 0=Sun..6=Sat
      const mondayOffset = dayOfWeek === 0 ? -6 : 1 - dayOfWeek;
      const weekStart = new Date(now.getFullYear(), now.getMonth(), now.getDate() + mondayOffset);
      weekStart.setHours(0, 0, 0, 0);
      const weekEnd = new Date(weekStart);
      weekEnd.setDate(weekStart.getDate() + 7);

      for (const order of ordersData) {
        const rawDate = order.ordered_on || order.created_at;
        if (!rawDate) continue;
        const orderDate = new Date(rawDate);
        if (Number.isNaN(orderDate.getTime())) continue;
        if (orderDate >= weekStart && orderDate < weekEnd) {
          const jsDay = orderDate.getDay();
          const idx = jsDay === 0 ? 6 : jsDay - 1;
          dailyStitching[idx] += paiseToRupees(order.total_paise);
        }
      }

      const formatReminder = (garment, isLate) => {
        const order = ordersData.find((o) => o.id === garment.order_id);
        const customer = order ? customersById.get(order.customer_id) : null;
        const tag = garment.tag_no ? `#${garment.tag_no}` : '';
        const type = garment.garment_type || 'Garment';
        const name = customer?.name || 'Customer';
        const prefix = isLate ? 'Late' : 'Tomorrow';
        return {
          _id: garment.id,
          orderId: garment.order_id,
          isLate,
          message: `${prefix}: ${type} ${tag} — ${name}`.replace(/\s+/g, ' ').trim(),
          createdAt: garment.due_date || garment.updated_at || garment.created_at,
        };
      };

      const reminders = [
        ...(todayData.late || []).map((g) => formatReminder(g, true)),
        ...(todayData.tomorrow || []).map((g) => formatReminder(g, false)),
      ];

      setStats({
        todayDelivery: (todayData.today || []).length,
        lateDelivery: (todayData.late || []).length,
        incomingOrders: ordersData.length,
        totalCustomers: customersData.length,
        totalRevenue: paiseToRupees(totalRevenuePaise),
        recentOrders,
        reminders,
        dailyStitching,
        machinePerformance: [],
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
      const garment = target?.garments?.[0];
      if (!garment) return;
      await api.patch(`/garments/${garment.id}`, {
        status: String(newStatus).toLowerCase(),
        version: garment.version,
      });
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
    perfTab,
    setPerfTab,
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
