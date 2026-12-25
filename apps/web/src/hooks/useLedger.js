/* src/hooks/useLedger.js */
import { useState, useEffect } from 'react';
import { api } from '../services/api';
import { normalizeOrder, rupeesToPaise, unwrapData } from '../services/v1Adapters';

export const useLedger = () => {
  const [transactions, setTransactions] = useState([]);
  const [orders, setOrders] = useState([]);
  const [loading, setLoading] = useState(false);

  const fetchOrders = async () => {
    try {
      const [ordersRes, balancesRes] = await Promise.all([
        api.get('/orders'),
        api.get('/balances').catch(() => ({ data: { balances: [] } })),
      ]);
      const balanceByOrder = new Map(
        (unwrapData(balancesRes)?.balances || []).map((b) => [b.order_id, Number(b.balance_paise || 0)])
      );
      const rows = (unwrapData(ordersRes)?.orders || []).map((o) =>
        normalizeOrder(o, { balancePaise: balanceByOrder.get(o.id) })
      );
      setOrders(rows);
      setTransactions(
        rows
          .filter((o) => o.payment.paidAmount > 0)
          .map((o) => ({
            id: o.id,
            orderId: o.id,
            amount: o.payment.paidAmount,
            type: 'Credit',
            description: `Paid for ${o.orderId}`,
            date: o.date,
          }))
      );
    } catch (err) {
      console.error('Failed to fetch orders:', err);
    }
  };

  const loadData = async () => {
    setLoading(true);
    await fetchOrders();
    setLoading(false);
  };

  useEffect(() => {
    loadData();
  }, []);

  const addOrder = async (order) => {
    try {
      const res = await api.post('/orders', order);
      const data = unwrapData(res);
      const created = normalizeOrder(data?.order, {
        garments: data?.garments || [],
        balancePaise: data?.balancePaise,
      });
      setOrders((prev) => [created, ...prev]);
      return created;
    } catch (err) {
      console.error('Failed to add order:', err);
      throw err;
    }
  };

  const updateOrderStatus = async (orderId, newStatus) => {
    try {
      const target = orders.find((o) => o.id === orderId);
      const garment = target?.garments?.[0];
      if (!garment) return null;
      await api.patch(`/garments/${garment.id}`, {
        status: String(newStatus).toLowerCase(),
        version: garment.version,
      });
      await fetchOrders();
    } catch (err) {
      console.error('Failed to update order status:', err);
      throw err;
    }
  };

  const addTransaction = async (tx) => {
    try {
      if (tx.orderId) {
        await api.post(`/orders/${tx.orderId}/payments`, {
          kind: tx.type === 'Debit' ? 'refund' : 'payment',
          amountPaise: rupeesToPaise(tx.amount),
          method: tx.method || 'cash',
        });
        await fetchOrders();
      }
    } catch (err) {
      console.error('Failed to add transaction:', err);
      throw err;
    }
  };

  return {
    transactions,
    orders,
    addOrder,
    updateOrderStatus,
    addTransaction,
    loading,
    refreshLedger: loadData,
  };
};
