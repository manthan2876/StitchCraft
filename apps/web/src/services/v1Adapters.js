// Normalization helpers between StitchCraft /v1 API envelopes and web UI shapes.

export const unwrapData = (response) => response?.data ?? response;

export const paiseToRupees = (paise) => {
  const value = Number(paise ?? 0);
  return Number.isFinite(value) ? value / 100 : 0;
};

export const rupeesToPaise = (rupees) => {
  const value = Number(rupees ?? 0);
  if (!Number.isFinite(value) || value < 0) return 0;
  return Math.round(value * 100);
};

export const normalizeCustomer = (customer) => {
  if (!customer) return null;
  const id = customer.id || customer._id;
  return {
    ...customer,
    id,
    _id: id,
    householdId: customer.household_id || customer.householdId || null,
    address: customer.address || customer.notes || '',
    customerId: customer.customerId || (id ? `CUST-${String(id).slice(0, 6).toUpperCase()}` : ''),
    ordersCount: customer.ordersCount ?? 0,
  };
};

export const normalizeGarment = (garment) => {
  if (!garment) return null;
  const id = garment.id || garment._id;
  return {
    ...garment,
    id,
    _id: id,
    orderId: garment.order_id || garment.orderId,
    tagNo: garment.tag_no ?? garment.tagNo,
    garmentType: garment.garment_type || garment.garmentType || 'blouse',
    notes: garment.notes || '',
    fabric: garment.notes || garment.fabric || '',
    dueDate: garment.due_date || garment.dueDate,
    pricePaise: Number(garment.price_paise ?? garment.pricePaise ?? 0),
    liningPaise: Number(garment.lining_paise ?? garment.liningPaise ?? 0),
    price: paiseToRupees(garment.price_paise ?? garment.pricePaise ?? 0),
    hasSample: Boolean(garment.has_sample ?? garment.hasSample),
    alterationCount: Number(garment.alteration_count ?? garment.alterationCount ?? 0),
    sampleReturnedAt: garment.sample_returned_at || garment.sampleReturnedAt || null,
    deliveredAt: garment.delivered_at || garment.deliveredAt || null,
  };
};

export const normalizePayment = (payment) => {
  if (!payment) return null;
  const id = payment.id || payment._id;
  const amountPaise = Number(payment.amount_paise ?? payment.amountPaise ?? 0);
  return {
    ...payment,
    id,
    _id: id,
    orderId: payment.order_id || payment.orderId,
    amountPaise,
    amount: paiseToRupees(amountPaise),
    paymentType: payment.method || payment.paymentType || 'cash',
    type: payment.kind === 'refund' ? 'Debit' : 'Credit',
    date: payment.paid_at || payment.created_at || payment.date,
  };
};

export const normalizeOrder = (order, { garments = [], payments = [], photos = [], customer = null, balancePaise = undefined, hasActiveShareLink = false } = {}) => {
  if (!order) return null;
  const id = order.id || order._id;
  const normalizedGarments = garments.map(normalizeGarment);
  const normalizedPayments = payments.map(normalizePayment);
  const primaryGarment = normalizedGarments[0];
  const totalPaise = Number(order.total_paise ?? order.totalPaise ?? 0);
  const paidPaise = normalizedPayments.reduce(
    (sum, p) => sum + (p.kind === 'refund' ? -p.amountPaise : p.amountPaise),
    0,
  );
  const resolvedBalancePaise = balancePaise !== undefined
    ? Math.max(0, Number(balancePaise))
    : Math.max(0, totalPaise - paidPaise);
  const totalAmount = paiseToRupees(totalPaise);
  const paidAmount = paiseToRupees(totalPaise - resolvedBalancePaise);
  const balanceAmount = paiseToRupees(resolvedBalancePaise);
  const rawStatus = primaryGarment?.status || order.status || 'pending';
  const displayStatus = rawStatus.charAt(0).toUpperCase() + rawStatus.slice(1);

  const resolvedTagNo = order.tag_no ?? order.tagNo ?? primaryGarment?.tagNo ?? null;
  const displayTag = resolvedTagNo ? `#${resolvedTagNo}` : (id ? `ORD-${String(id).slice(0, 6).toUpperCase()}` : '');
  const totalLiningPaise = normalizedGarments.reduce((sum, g) => sum + Number(g?.liningPaise || 0), 0);

  const primaryPhoto = (photos || []).find((p) => p?.signedUrl || p?.storage_path) || null;
  const hasMaap = Boolean(primaryGarment?.hasSample || primaryPhoto);
  const measurementsSnapshot = order.measurements_snapshot || order.measurementsSnapshot || null;

  const items = normalizedGarments.map((g) => ({
    id: g.id,
    name: g.garmentType,
    apparelType: g.garmentType,
    status: g.status ? g.status.charAt(0).toUpperCase() + g.status.slice(1) : 'Pending',
    quantity: 1,
    price: g.price,
    liningPaise: g.liningPaise,
    liningAmount: paiseToRupees(g.liningPaise),
    fabric: g.notes || '',
    notes: g.notes || '',
    dueDate: g.dueDate,
  }));

  return {
    ...order,
    id,
    _id: id,
    tagNo: resolvedTagNo,
    liningPaise: totalLiningPaise,
    liningAmount: paiseToRupees(totalLiningPaise),
    hasLining: totalLiningPaise > 0,
    measurementType: hasMaap ? 'Maap' : 'Measurements',
    measurementsSnapshot,
    hasActiveShareLink: Boolean(hasActiveShareLink),
    maapImageUrl: primaryPhoto?.signedUrl || primaryPhoto?.storage_path || null,
    photos: photos || [],
    orderNumber: order.order_number || order.orderNumber || null,
    orderId: order.order_number || order.orderNumber || order.orderId || displayTag,
    customerId: order.customer_id || order.customerId,
    customerName: customer?.name || order.customerName || 'Customer',
    customerPhone: customer?.phone || order.customerPhone || '',
    apparelType: primaryGarment?.garmentType || order.apparelType || 'Garment',
    fabric: primaryGarment?.notes || order.fabric || '',
    date: order.ordered_on || order.created_at || order.date,
    deliveryDate: primaryGarment?.dueDate || order.deliveryDate || order.ordered_on,
    status: displayStatus,
    rawStatus,
    price: totalAmount,
    totalPaise,
    balancePaise: resolvedBalancePaise,
    garments: normalizedGarments,
    items,
    payments: normalizedPayments,
    payment: {
      totalAmount,
      paidAmount,
      balanceAmount,
      paymentStatus: paidAmount >= totalAmount && totalAmount > 0
        ? 'Paid'
        : paidAmount > 0
          ? 'Partial'
          : 'Unpaid',
    },
    notesList: order.notes ? [{ text: order.notes, addedAt: order.updated_at || order.created_at, createdAt: order.updated_at || order.created_at }] : [],
  };
};

export const normalizePublicInvoice = (payload) => {
  const data = unwrapData(payload);
  if (!data) return null;
  const items = (data.items || []).map((item) => ({
    ...item,
    name: item.type,
    apparelType: item.type,
    quantity: 1,
    price: paiseToRupees(Number(item.pricePaise || 0) + Number(item.liningPaise || 0)),
  }));
  const totalAmount = paiseToRupees(data.totalPaise);
  const paidAmount = paiseToRupees(Number(data.paidPaise || 0) - Number(data.refundedPaise || 0));
  return {
    ...data,
    orderId: data.invoiceNumber,
    date: data.issuedOn,
    deliveryDate: items[0]?.dueDate || data.issuedOn,
    customerName: data.customer?.name || 'Customer',
    apparelType: items[0]?.type || 'Garment',
    price: totalAmount,
    items,
    payment: {
      totalAmount,
      paidAmount,
      balanceAmount: paiseToRupees(data.balancePaise),
    },
  };
};
