import { useState, useEffect } from 'react';
import { useParams, useNavigate } from 'react-router-dom';
import { api } from '../../../services/api';
import { getSignedUrl } from '../../../services/storage';
import { normalizeOrder, rupeesToPaise, unwrapData } from '../../../services/v1Adapters';

export const useOrderDetails = () => {
  const { id } = useParams();
  const navigate = useNavigate();
  const [order, setOrder] = useState(null);
  const [loading, setLoading] = useState(true);
  const [fetchError, setFetchError] = useState('');
  const [maapSignedUrl, setMaapSignedUrl] = useState('');

  // Payment Modal states
  const [isPaymentModalOpen, setIsPaymentModalOpen] = useState(false);
  const [payAmount, setPayAmount] = useState('');
  const [payType, setPayType] = useState('Cash');
  const [paymentLoading, setPaymentLoading] = useState(false);
  const [paymentError, setPaymentError] = useState('');

  // Delete Order states
  const [isDeleteModalOpen, setIsDeleteModalOpen] = useState(false);
  const [deleteLoading, setDeleteLoading] = useState(false);
  const [deleteError, setDeleteError] = useState('');

  // Notes states
  const [noteText, setNoteText] = useState('');
  const [noteLoading, setNoteLoading] = useState(false);
  const [noteError, setNoteError] = useState('');

  const fetchOrderDetails = async () => {
    setLoading(true);
    setFetchError('');
    try {
      const res = await api.get(`/orders/${id}`);
      const data = unwrapData(res);
      let customer = null;
      if (data?.order?.customer_id) {
        try {
          const custRes = await api.get(`/customers/${data.order.customer_id}`);
          customer = unwrapData(custRes)?.customer || null;
        } catch {
          customer = null;
        }
      }
      setOrder(normalizeOrder(data?.order, {
        customer,
        garments: data?.garments || [],
        payments: data?.payments || [],
        photos: data?.photos || [],
        balancePaise: data?.balancePaise,
      }));
    } catch (err) {
      console.error('Failed to fetch order details:', err);
      setFetchError(err.message || 'Failed to fetch order details');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchOrderDetails();
  }, [id]);

  useEffect(() => {
    const fetchSignedUrl = async () => {
      if (order && order.maapImageUrl) {
        if (order.maapImageUrl.startsWith('http://') || order.maapImageUrl.startsWith('https://')) {
          setMaapSignedUrl(order.maapImageUrl);
        } else {
          const url = await getSignedUrl('maap-images', order.maapImageUrl);
          if (url) {
            setMaapSignedUrl(url);
          }
        }
      }
    };
    fetchSignedUrl();
  }, [order]);

  const handleRecordPayment = async (e) => {
    e.preventDefault();
    const parsedAmount = Number(payAmount);
    if (!payAmount || isNaN(parsedAmount) || parsedAmount <= 0) {
      setPaymentError('Please enter a valid positive payment amount.');
      return;
    }
    const asterPrice = order?.needsAster ? ((order.asterSellingPrice || 0) * (order.asterQuantity || 0)) : 0;
    const totalValue = (order?.price || 0) + asterPrice;
    const balanceAmount = order?.payment
      ? Math.max(0, order.payment.totalAmount - order.payment.paidAmount)
      : totalValue;

    if (parsedAmount > balanceAmount) {
      setPaymentError(`Payment amount (₹${parsedAmount}) cannot exceed the remaining balance (₹${balanceAmount}).`);
      return;
    }
    setPaymentLoading(true);
    setPaymentError('');
    try {
      await api.post(`/orders/${id}/payments`, {
        kind: 'payment',
        amountPaise: rupeesToPaise(parsedAmount),
        method: String(payType || 'cash').toLowerCase(),
      });
      await fetchOrderDetails();
      setIsPaymentModalOpen(false);
      setPayAmount('');
    } catch (err) {
      setPaymentError(err.message || 'Failed to record payment.');
    } finally {
      setPaymentLoading(false);
    }
  };

  const handleDeleteOrder = async () => {
    setDeleteLoading(true);
    setDeleteError('');
    try {
      await api.delete(`/orders/${id}`, { version: order?.version });
      navigate('/orders');
    } catch (err) {
      setDeleteError(err.message || 'Failed to delete order.');
    } finally {
      setDeleteLoading(false);
    }
  };

  const handleCancelOrder = async () => {
    if (!order) return;
    try {
      await api.post(`/orders/${id}/cancel`, { version: order.version });
      await fetchOrderDetails();
    } catch (err) {
      console.error('Failed to cancel order:', err);
      alert(err.message || 'Failed to cancel order.');
    }
  };

  const getShareLinkCacheKey = (orderId) => `stitchcraft_share_link_${orderId}`;

  const readCachedShareLink = (orderId) => {
    try {
      const raw = localStorage.getItem(getShareLinkCacheKey(orderId));
      if (!raw) return null;
      const parsed = JSON.parse(raw);
      if (!parsed?.url) return null;
      if (parsed.expiresAt && new Date(parsed.expiresAt).getTime() <= Date.now()) {
        localStorage.removeItem(getShareLinkCacheKey(orderId));
        return null;
      }
      return parsed;
    } catch {
      return null;
    }
  };

  const handleCreateShareLink = async ({ silent = false, copy = true, forceNew = false } = {}) => {
    try {
      if (!forceNew) {
        const cached = readCachedShareLink(id);
        if (cached?.url) {
          if (copy && navigator.clipboard?.writeText) {
            await navigator.clipboard.writeText(cached.url).catch(() => {});
          }
          return cached.url;
        }
      }

      const res = await api.post(`/orders/${id}/share-link`, {});
      const data = unwrapData(res);
      const token = data?.token;
      const shareUrl = token ? `${window.location.origin}/invoice/share/${token}` : data?.url;
      if (shareUrl) {
        try {
          localStorage.setItem(
            getShareLinkCacheKey(id),
            JSON.stringify({
              url: shareUrl,
              token: token || null,
              expiresAt: data?.shareLink?.expires_at || null,
            }),
          );
        } catch {
          // Ignore storage quota errors
        }
      }
      if (copy && shareUrl && navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(shareUrl).catch(() => {});
      }
      return shareUrl;
    } catch (err) {
      console.error('Failed to create share link:', err);
      if (!silent) {
        alert(err.message || 'Failed to create share link.');
      }
      return null;
    }
  };

  const handleRevokeShareLink = async () => {
    try {
      await api.delete(`/orders/${id}/share-link`);
      try {
        localStorage.removeItem(getShareLinkCacheKey(id));
      } catch {
        // Ignore storage errors
      }
      alert('Invoice share link revoked.');
    } catch (err) {
      console.error('Failed to revoke share link:', err);
      alert(err.message || 'No active share link to revoke.');
    }
  };

  const handleAlterGarment = async (dueDate) => {
    const garment = order?.garments?.[0];
    if (!garment) return;
    try {
      await api.post(`/garments/${garment.id}/alteration`, { dueDate });
      await fetchOrderDetails();
    } catch (err) {
      console.error('Failed to send garment for alteration:', err);
      alert(err.message || 'Failed to schedule alteration.');
      throw err;
    }
  };

  const handleStatusChange = async (newStatus) => {
    try {
      const garment = order?.garments?.[0];
      if (!garment) return;
      await api.patch(`/garments/${garment.id}`, {
        status: String(newStatus).toLowerCase(),
        version: garment.version,
      });
      await fetchOrderDetails();
    } catch (err) {
      console.error('Failed to update status:', err);
      alert(err.message || 'Failed to update status.');
    }
  };

  const handleAddNote = async (e) => {
    e.preventDefault();
    if (!noteText.trim() || !order) return;
    setNoteLoading(true);
    setNoteError('');
    try {
      const combinedNotes = order.notes ? `${order.notes}\n${noteText.trim()}` : noteText.trim();
      await api.patch(`/orders/${id}`, {
        notes: combinedNotes,
        version: order.version,
      });
      await fetchOrderDetails();
      setNoteText('');
    } catch (err) {
      setNoteError(err.message || 'Failed to add note.');
    } finally {
      setNoteLoading(false);
    }
  };

  return {
    id,
    order,
    loading,
    maapSignedUrl,
    isPaymentModalOpen,
    setIsPaymentModalOpen,
    payAmount,
    setPayAmount,
    payType,
    setPayType,
    paymentLoading,
    paymentError,
    setPaymentError,
    isDeleteModalOpen,
    setIsDeleteModalOpen,
    deleteLoading,
    deleteError,
    handleRecordPayment,
    handleDeleteOrder,
    handleCancelOrder,
    handleCreateShareLink,
    handleRevokeShareLink,
    handleAlterGarment,
    handleStatusChange,
    noteText,
    setNoteText,
    noteLoading,
    noteError,
    handleAddNote,
    fetchError,
    refetchOrder: fetchOrderDetails,
  };
};

