import { useState, useEffect } from 'react';
import { useParams, useNavigate } from 'react-router-dom';
import { api } from '../../../services/api';
import { getSignedUrl } from '../../../services/storage';
import {
  createClientUuid,
  formatOrderCode,
  paiseToRupees,
  rupeesToPaise,
  unwrapData,
} from '../../../utils/v3Formatters';
import { useLanguage } from '../../../context/LanguageContext';
import { useLocalizedValidators } from '../../../hooks/useLocalizedValidators';

const decorateOrderDetail = (order, { customer, garments, payments, balancePaise, hasActiveShareLink }) => {
  if (!order) return null;
  const totalPaise = Number(order.total_paise ?? 0);
  const paidPaise = Number(order.paid_paise ?? 0);
  const resolvedBalancePaise = balancePaise !== undefined ? Number(balancePaise) : Number(order.balance_paise ?? 0);
  const totalAmount = paiseToRupees(totalPaise);
  const paidAmount = paiseToRupees(paidPaise);
  const balanceAmount = paiseToRupees(resolvedBalancePaise);
  const primaryGarment = garments[0] || null;
  const rawStatus = order.cancelled_at ? 'cancelled' : (primaryGarment?.status || 'pending');
  const displayStatus = rawStatus.charAt(0).toUpperCase() + rawStatus.slice(1);

  return {
    ...order,
    orderCode: formatOrderCode(order.order_no),
    orderId: formatOrderCode(order.order_no),
    customerId: order.customer_id,
    customerName: customer?.name || 'Customer',
    customerPhone: customer?.phone || '',
    apparelType: primaryGarment?.type_name || 'Garment',
    date: order.ordered_on || order.created_at,
    deliveryDate: primaryGarment?.due_date || order.ordered_on,
    status: displayStatus,
    rawStatus,
    price: totalAmount,
    totalPaise,
    paidPaise,
    balancePaise: resolvedBalancePaise,
    hasActiveShareLink: Boolean(hasActiveShareLink),
    garments: garments.map((g) => ({
      ...g,
      typeName: g.type_name,
      dueDate: g.due_date,
      price: paiseToRupees(g.price_paise),
      liningAmount: paiseToRupees(g.lining_paise),
      alterationCount: Number(g.alteration_count || 0),
    })),
    payments: payments.map((p) => ({
      ...p,
      amount: paiseToRupees(p.amount_paise),
      paymentType: p.method || 'cash',
      type: p.kind === 'refund' ? 'Debit' : 'Credit',
      date: p.paid_at || p.created_at,
    })),
    payment: {
      totalAmount,
      paidAmount,
      balanceAmount,
      paymentStatus: resolvedBalancePaise <= 0 && totalPaise > 0 ? 'Paid' : paidPaise > 0 ? 'Partial' : 'Unpaid',
    },
    notesList: order.notes ? [{ text: order.notes, addedAt: order.updated_at || order.created_at }] : [],
  };
};

export const useOrderDetails = () => {
  const { id } = useParams();
  const navigate = useNavigate();
  const { t } = useLanguage();
  const { validateNumber, formatApiError } = useLocalizedValidators();
  const [order, setOrder] = useState(null);
  const [loading, setLoading] = useState(true);
  const [fetchError, setFetchError] = useState('');
  const [photoUrls, setPhotoUrls] = useState({ cloth: '', sample: '', design: '' });
  const [hasActiveShareLink, setHasActiveShareLink] = useState(false);
  const [staleEdit, setStaleEdit] = useState(null);

  const [isPaymentModalOpen, setIsPaymentModalOpen] = useState(false);
  const [payAmount, setPayAmount] = useState('');
  const [payType, setPayType] = useState('cash');
  const [payKind, setPayKind] = useState('payment');
  const [paymentLoading, setPaymentLoading] = useState(false);
  const [paymentError, setPaymentError] = useState('');

  const [isDeleteModalOpen, setIsDeleteModalOpen] = useState(false);
  const [deleteLoading, setDeleteLoading] = useState(false);
  const [deleteError, setDeleteError] = useState('');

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
      setHasActiveShareLink(Boolean(data?.hasActiveShareLink));
      setOrder(
        decorateOrderDetail(data?.order, {
          customer,
          garments: data?.garments || [],
          payments: data?.payments || [],
          balancePaise: data?.balancePaise,
          hasActiveShareLink: Boolean(data?.hasActiveShareLink),
        }),
      );
      setStaleEdit(null);
    } catch (err) {
      setFetchError(err.message || 'Failed to fetch order details');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchOrderDetails();
  }, [id]);

  useEffect(() => {
    let cancelled = false;
    const primary = order?.garments?.[0];
    if (!primary) {
      setPhotoUrls({ cloth: '', sample: '', design: '' });
      return () => { cancelled = true; };
    }
    const resolve = async (path) => {
      if (!path) return '';
      if (path.startsWith('http://') || path.startsWith('https://')) return path;
      return (await getSignedUrl('maap-images', path)) || '';
    };
    Promise.all([
      resolve(primary.cloth_photo_path),
      resolve(primary.sample_photo_path),
      resolve(primary.design_photo_path),
    ]).then(([cloth, sample, design]) => {
      if (!cancelled) setPhotoUrls({ cloth, sample, design });
    });
    return () => { cancelled = true; };
  }, [order]);

  const handleRecordPayment = async (e) => {
    e.preventDefault();
    const maxAmount = payKind === 'refund'
      ? Number(order?.payment?.paidAmount || 0)
      : Number(order?.payment?.balanceAmount || 0);

    const amountLabel = t('fieldAmount') === 'fieldAmount' ? 'Amount' : t('fieldAmount');
    const amountErr = validateNumber(payAmount, amountLabel, {
      allowZero: false,
      min: 1,
      max: maxAmount > 0 ? maxAmount : undefined,
    });
    if (amountErr) {
      setPaymentError(amountErr);
      return;
    }

    setPaymentLoading(true);
    setPaymentError('');
    try {
      await api.post(`/orders/${id}/payments`, {
        id: createClientUuid(),
        kind: payKind,
        amountPaise: rupeesToPaise(Number(payAmount)),
        method: String(payType || 'cash').toLowerCase(),
      });
      await fetchOrderDetails();
      setIsPaymentModalOpen(false);
      setPayAmount('');
    } catch (err) {
      setPaymentError(formatApiError(err));
    } finally {
      setPaymentLoading(false);
    }
  };

  const handleDeleteOrder = async () => {
    setDeleteLoading(true);
    setDeleteError('');
    try {
      await api.delete(`/orders/${id}`);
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
      const choice = window.prompt(
        'How should this cancelled order be resolved? Enter "refund" or "forfeit":',
        'refund',
      );
      if (!choice) return;
      const resolution = choice.trim().toLowerCase();
      if (!['refund', 'forfeit'].includes(resolution)) {
        alert('Please enter either "refund" or "forfeit".');
        return;
      }
      await api.post(`/orders/${id}/cancel`, { cancelResolution: resolution });
      await fetchOrderDetails();
    } catch (err) {
      alert(err.message || 'Failed to cancel order.');
    }
  };

  const handleCreateShareLink = async ({ silent = false, copy = true } = {}) => {
    try {
      const res = await api.post(`/orders/${id}/share-link`, {});
      const data = unwrapData(res);
      const token = data?.token;
      const shareUrl = token ? `${window.location.origin}/invoice/${token}` : data?.url;
      if (shareUrl) {
        setHasActiveShareLink(true);
        if (copy && navigator.clipboard?.writeText) {
          await navigator.clipboard.writeText(shareUrl).catch(() => {});
        }
      }
      return shareUrl;
    } catch (err) {
      if (!silent) alert(err.message || 'Failed to create share link.');
      return null;
    }
  };

  const handleRevokeShareLink = async () => {
    try {
      await api.delete(`/orders/${id}/share-link`);
      setHasActiveShareLink(false);
      alert('Invoice share link revoked.');
    } catch (err) {
      alert(err.message || 'No active share link to revoke.');
    }
  };

  const handleAlterGarment = async () => {
    const garment = order?.garments?.[0];
    if (!garment) return;
    try {
      await api.post(`/garments/${garment.id}/alteration`, {
        alterationDelta: 1,
        mutationId: createClientUuid(),
      });
      await fetchOrderDetails();
    } catch (err) {
      alert(err.message || 'Failed to record alteration.');
      throw err;
    }
  };

  const handleStatusChange = async (newStatus) => {
    const garments = order?.garments || [];
    if (garments.length === 0) return;
    const v3Status = String(newStatus).toLowerCase();
    try {
      await Promise.all(
        garments.map((g) =>
          api.patch(`/garments/${g.id}`, {
            status: v3Status,
            version: g.version,
            mutationId: createClientUuid(),
          }),
        ),
      );
      await fetchOrderDetails();
    } catch (err) {
      if (err.code === 'STALE_VERSION' || err.code === 'INVALID_STATUS_TRANSITION' || err.code === 'ORDER_CLOSED') {
        setStaleEdit({
          code: err.code,
          message: err.message || 'This garment changed, please review.',
          serverRow: err.serverRow || null,
          unsentPatch: { status: v3Status },
        });
        return;
      }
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
      if (err.code === 'STALE_VERSION') {
        setStaleEdit({
          code: err.code,
          message: err.message || 'This order changed, please review.',
          serverRow: err.serverRow || null,
          unsentPatch: { notes: noteText.trim() },
        });
        return;
      }
      setNoteError(err.message || 'Failed to add note.');
    } finally {
      setNoteLoading(false);
    }
  };

  return {
    id,
    order,
    loading,
    photoUrls,
    maapSignedUrl: photoUrls.sample || photoUrls.cloth || photoUrls.design || '',
    staleEdit,
    dismissStaleEdit: () => setStaleEdit(null),
    isPaymentModalOpen,
    setIsPaymentModalOpen,
    payAmount,
    setPayAmount,
    payType,
    setPayType,
    payKind,
    setPayKind,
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
    hasActiveShareLink,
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
