/* src/pages/EditOrder.jsx */
import React, { useState, useEffect } from 'react';
import { useParams, useNavigate, Link } from 'react-router-dom';
import { useLanguage } from '../context/LanguageContext';
import { api } from '../services/api';
import { formatOrderCode, paiseToRupees, rupeesToPaise, unwrapData } from '../utils/v3Formatters';
import Card from '../components/common/Card';
import Dropdown from '../components/common/Dropdown';
import DatePicker from '../components/common/DatePicker';
import Button from '../components/common/Button';
import InputField from '../components/common/InputField';
import { MdArrowBack, MdSave, MdDelete, MdClose } from 'react-icons/md';
import { useLocalizedValidators } from '../hooks/useLocalizedValidators';

const statusList = ['Pending', 'Stitching', 'Ready', 'Delivered', 'Cancelled'];

const toDisplayStatus = (raw) => {
    const s = String(raw || 'pending').toLowerCase();
    return s.charAt(0).toUpperCase() + s.slice(1);
};

export const EditOrder = () => {
    const { id } = useParams();
    const navigate = useNavigate();
    const { t } = useLanguage();
    const { validateNumber, validateDate } = useLocalizedValidators();
    const [loading, setLoading] = useState(true);
    const [saving, setSaving] = useState(false);
    const [error, setError] = useState('');
    const [fieldErrors, setFieldErrors] = useState({});

    const [isDeleteModalOpen, setIsDeleteModalOpen] = useState(false);
    const [deleteLoading, setDeleteLoading] = useState(false);
    const [deleteError, setDeleteError] = useState('');

    const [orderMeta, setOrderMeta] = useState({
        orderId: '',
        customerName: '',
        apparelType: '',
        version: null,
        status: 'Pending',
        deliveryDate: '',
    });
    const [garmentForms, setGarmentForms] = useState([]);
    const [fallbackForm, setFallbackForm] = useState({
        price: '',
        needsAster: false,
        asterSellingPrice: '',
    });

    const tf = (key, fallback) => {
        const val = t(key);
        return val === key ? fallback : val;
    };

    useEffect(() => {
        const fetchOrder = async () => {
            try {
                const res = await api.get(`/orders/${id}`);
                const data = unwrapData(res);
                const orderRow = data?.order;
                const garmentList = (data?.garments || []).map((g) => ({
                    ...g,
                    garmentType: g.type_name || 'Garment',
                    price: paiseToRupees(g.price_paise),
                    liningPaise: Number(g.lining_paise || 0),
                }));
                const primary = garmentList[0] || null;
                const normalized = {
                    ...orderRow,
                    orderId: orderRow?.order_code || formatOrderCode(orderRow?.order_no),
                    customerName: data?.customer?.name || 'Customer',
                    apparelType: primary?.garmentType || 'Garment',
                    status: orderRow?.cancelled_at ? 'Cancelled' : (primary?.status || 'Pending'),
                    deliveryDate: primary?.due_date || orderRow?.ordered_on,
                    price: paiseToRupees(orderRow?.total_paise ?? 0),
                    garments: garmentList,
                };

                setOrderMeta({
                    orderId: normalized.orderId,
                    customerName: normalized.customerName,
                    apparelType: normalized.apparelType,
                    version: normalized?.version ?? null,
                    status: toDisplayStatus(normalized.status),
                    deliveryDate: normalized.deliveryDate ? new Date(normalized.deliveryDate).toISOString().split('T')[0] : '',
                });

                const list = normalized?.garments || [];
                if (list.length > 0) {
                    setGarmentForms(list.map((g) => ({
                        id: g.id,
                        version: g.version,
                        garmentType: g.garmentType || 'Garment',
                        price: String(g.price ?? ''),
                        notes: g.notes || '',
                        needsAster: Boolean(g.liningPaise > 0),
                        asterSellingPrice: g.liningPaise > 0 ? String(g.liningPaise / 100) : '',
                    })));
                } else {
                    setFallbackForm({
                        price: String(normalized.price ?? ''),
                        needsAster: false,
                        asterSellingPrice: '',
                    });
                }
            } catch (err) {
                console.error(err);
                setError(tf('failedLoadOrder', 'Failed to load order details.'));
            } finally {
                setLoading(false);
            }
        };
        fetchOrder();
    }, [id]);

    const updateGarmentField = (index, field, value) => {
        setGarmentForms((prev) => prev.map((g, i) => (i === index ? { ...g, [field]: value } : g)));
        setFieldErrors((prev) => {
            const key = `${index}.${field}`;
            if (!prev[key]) return prev;
            return { ...prev, [key]: '' };
        });
    };

    const handleSubmit = async (e) => {
        e.preventDefault();
        setError('');
        setFieldErrors({});

        const errs = {};

        const dateErr = validateDate(orderMeta.deliveryDate, tf('fieldDueDate', 'Delivery date'));
        if (dateErr) errs.deliveryDate = dateErr;

        if (garmentForms.length > 0) {
            garmentForms.forEach((g, idx) => {
                const priceErr = validateNumber(g.price, tf('fieldPrice', 'Price'), { allowZero: false });
                if (priceErr) errs[`${idx}.price`] = priceErr;

                if (g.needsAster) {
                    const spErr = validateNumber(g.asterSellingPrice, tf('liningCharge', 'Lining charge'), { allowZero: true });
                    if (spErr) errs[`${idx}.asterSellingPrice`] = spErr;
                }
            });
        } else {
            const priceErr = validateNumber(fallbackForm.price, tf('fieldPrice', 'Price'), { allowZero: false });
            if (priceErr) errs.price = priceErr;
        }

        if (Object.keys(errs).length > 0) {
            setFieldErrors(errs);
            setError(tf('valPleaseFixErrors', 'Please fix the highlighted fields.'));
            return;
        }

        setSaving(true);
        try {
            if (garmentForms.length > 0) {
                const sharedStatus = String(orderMeta.status).toLowerCase();
                await Promise.all(
                    garmentForms.map((g) => {
                        const newPricePaise = rupeesToPaise(Number(g.price));
                        const newLiningPaise = g.needsAster ? rupeesToPaise(parseFloat(g.asterSellingPrice) || 0) : 0;
                        return api.patch(`/garments/${g.id}`, {
                            status: sharedStatus,
                            dueDate: orderMeta.deliveryDate,
                            pricePaise: newPricePaise,
                            liningPaise: newLiningPaise,
                            notes: g.notes.trim() || null,
                            version: g.version,
                        });
                    }),
                );
            } else {
                const newPricePaise = rupeesToPaise(Number(fallbackForm.price));
                const newLiningPaise = fallbackForm.needsAster ? rupeesToPaise(parseFloat(fallbackForm.asterSellingPrice) || 0) : 0;
                await api.patch(`/orders/${id}`, {
                    totalPaise: Math.max(0, newPricePaise + newLiningPaise),
                    version: orderMeta.version,
                });
            }
            navigate(`/orders/${id}`);
        } catch (err) {
            setError(err.message || tf('failedUpdateOrder', 'Failed to update order.'));
            setSaving(false);
        }
    };

    const handleDeleteOrder = async () => {
        setDeleteLoading(true);
        setDeleteError('');
        try {
            await api.delete(`/orders/${id}`, { version: orderMeta.version });
            navigate('/orders');
        } catch (err) {
            setDeleteError(err.message || tf('failedDeleteOrder', 'Failed to delete order.'));
        } finally {
            setDeleteLoading(false);
        }
    };

    if (loading) return <div className="p-8 text-center text-text-muted text-sm">{tf('loadingOrder', 'Loading order...')}</div>;

    const isMultiGarment = garmentForms.length > 1;

    return (
        <div className="flex flex-col gap-6 select-none max-w-3xl mx-auto text-left">
            <div className="flex items-center justify-between">
                <Link to={`/orders/${id}`} className="flex items-center gap-1.5 text-xs text-text-muted hover:text-text-main font-bold transition-colors">
                    <MdArrowBack className="w-4 h-4" />
                    <span>{tf('backToOrder', 'Back to Order')}</span>
                </Link>
            </div>

            <Card className="flex flex-col gap-6">
                <div className="border-b border-border-subtle pb-4 flex items-start justify-between gap-4">
                    <div>
                        <h2 className="text-xl font-bold text-text-main tracking-wide">
                            {tf('editOrder', 'Edit Order')}: <span className="text-color-accent-purple">{orderMeta.orderId}</span>
                        </h2>
                        <p className="text-xs text-text-muted mt-0.5 font-semibold">
                            {tf('editOrderSub', 'Update project details for')} {orderMeta.customerName}
                            {!isMultiGarment && orderMeta.apparelType
                                ? `'s ${tf('apparel' + orderMeta.apparelType, orderMeta.apparelType)}`
                                : ''}
                        </p>
                    </div>
                    {garmentForms.length > 0 && (
                        <span className="text-[10px] font-bold text-color-accent-purple bg-color-accent-purple/10 px-2.5 py-1 rounded-full whitespace-nowrap">
                            {garmentForms.length} {garmentForms.length === 1 ? 'Garment' : 'Garments'}
                        </span>
                    )}
                </div>

                <form onSubmit={handleSubmit} noValidate className="flex flex-col gap-6">
                    <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
                        <div className="flex flex-col gap-1.5">
                            <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('customerName', 'Customer Name')}</label>
                            <div className="px-4 py-3 bg-bg-primary/50 border border-border-subtle rounded-xl text-text-main/50 text-sm font-semibold cursor-not-allowed">
                                {orderMeta.customerName}
                            </div>
                        </div>

                        {!isMultiGarment && (
                            <div className="flex flex-col gap-1.5">
                                <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('apparelCategory', 'Apparel Category')}</label>
                                <div className="px-4 py-3 bg-bg-primary/50 border border-border-subtle rounded-xl text-text-main/50 text-sm font-semibold cursor-not-allowed">
                                    {orderMeta.apparelType ? tf('apparel' + orderMeta.apparelType, orderMeta.apparelType) : '—'}
                                </div>
                            </div>
                        )}

                        <DatePicker
                            label={tf('deliveryDeadline', 'Delivery Deadline')}
                            value={orderMeta.deliveryDate}
                            onChange={(val) => {
                                setOrderMeta((prev) => ({ ...prev, deliveryDate: val }));
                                setFieldErrors((prev) => ({ ...prev, deliveryDate: '' }));
                            }}
                            required
                            error={fieldErrors.deliveryDate}
                        />

                        <div className="flex flex-col gap-1.5">
                            <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('productionStatus', 'Production Status')}</label>
                            <Dropdown
                                value={orderMeta.status}
                                onChange={(val) => setOrderMeta((prev) => ({ ...prev, status: val }))}
                                ariaLabel={tf('productionStatus', 'Production Status')}
                                options={statusList.map((s) => ({
                                    value: s,
                                    label: tf('status' + s, s),
                                }))}
                            />
                        </div>
                    </div>

                    {garmentForms.length > 0 ? (
                        <div className="flex flex-col gap-5">
                            {garmentForms.map((g, idx) => (
                                <div
                                    key={g.id}
                                    className={
                                        isMultiGarment
                                            ? 'p-4 bg-bg-secondary/60 border border-border-subtle rounded-2xl flex flex-col gap-4'
                                            : 'flex flex-col gap-6'
                                    }
                                >
                                    {isMultiGarment && (
                                        <div className="flex items-center justify-between border-b border-border-subtle pb-2">
                                            <span className="text-xs font-black text-text-main uppercase tracking-wider capitalize">
                                                #{idx + 1} · {tf('apparel' + g.garmentType, g.garmentType)}
                                            </span>
                                        </div>
                                    )}

                                    <div className="grid grid-cols-1 md:grid-cols-2 gap-5">
                                        <InputField
                                            label={isMultiGarment ? tf('price', 'Garment Price') : tf('totalOrderValue', 'Total Order Value')}
                                            type="number"
                                            value={g.price}
                                            onChange={(e) => updateGarmentField(idx, 'price', e.target.value)}
                                            required
                                            error={fieldErrors[`${idx}.price`]}
                                        />
                                        <InputField
                                            label={tf('fabricDetails', 'Fabric Details / Note')}
                                            type="text"
                                            placeholder={tf('fabricDetailsPlaceholder', 'e.g. Silk blend, provided by customer')}
                                            value={g.notes}
                                            onChange={(e) => updateGarmentField(idx, 'notes', e.target.value)}
                                        />

                                        <div className="flex items-center justify-between bg-bg-secondary border border-border-subtle rounded-xl px-4 py-3 md:col-span-2">
                                            <div>
                                                <p className="text-sm font-bold text-text-main">{tf('addAster', 'Lining Needed (Aster)')}</p>
                                                <p className="text-[10px] text-text-muted mt-0.5">{tf('addAsterDesc', 'Requires extra inner lining material')}</p>
                                            </div>
                                            <button
                                                type="button"
                                                onClick={() => {
                                                    const next = !g.needsAster;
                                                    updateGarmentField(idx, 'needsAster', next);
                                                    if (!next) updateGarmentField(idx, 'asterSellingPrice', '');
                                                }}
                                                className={`w-11 h-6 rounded-full border-2 transition-all cursor-pointer relative ${
                                                    g.needsAster
                                                        ? 'bg-color-accent-purple border-color-accent-purple'
                                                        : 'bg-bg-hover border-border-medium'
                                                }`}
                                            >
                                                <span className={`absolute top-0.5 w-4 h-4 rounded-full bg-white transition-all ${
                                                    g.needsAster ? 'left-[calc(100%-18px)]' : 'left-0.5'
                                                }`} />
                                            </button>
                                        </div>

                                        {g.needsAster && (
                                            <div className="flex flex-col gap-3 bg-color-accent-purple/5 border border-color-accent-purple/20 rounded-xl p-4 md:col-span-2">
                                                <p className="text-[10px] font-extrabold text-color-accent-purple uppercase tracking-wider">{tf('astarLiningDetails', 'Astar / Lining Details')}</p>
                                                <InputField
                                                    label={tf('liningSellingPriceLabel', 'Lining Charge (₹)')}
                                                    type="number"
                                                    min="0"
                                                    value={g.asterSellingPrice}
                                                    onChange={(e) => updateGarmentField(idx, 'asterSellingPrice', e.target.value)}
                                                    placeholder={tf('liningSellingPricePlaceholder', 'e.g. 150')}
                                                    error={fieldErrors[`${idx}.asterSellingPrice`]}
                                                />
                                            </div>
                                        )}
                                    </div>
                                </div>
                            ))}
                        </div>
                    ) : (
                        <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
                            <InputField
                                label={tf('totalOrderValue', 'Total Order Value')}
                                type="number"
                                value={fallbackForm.price}
                                onChange={(e) => { setFallbackForm((prev) => ({ ...prev, price: e.target.value })); setFieldErrors((prev) => ({ ...prev, price: '' })); }}
                                required
                                error={fieldErrors.price}
                            />
                        </div>
                    )}

                    {error && <p className="text-xs text-color-accent-pink font-bold text-center animate-pulse">{error}</p>}

                    <div className="flex justify-end gap-3 mt-4 border-t border-border-subtle pt-6 w-full">
                        <button type="button" onClick={() => setIsDeleteModalOpen(true)} className="mr-auto px-4 py-2 bg-rose-500/10 border border-rose-500/20 text-rose-500 rounded-xl text-xs font-bold hover:bg-rose-500/20 active:scale-98 transition-all cursor-pointer flex items-center gap-1.5">
                            <MdDelete className="w-4 h-4 text-color-accent-pink" />
                            <span>{tf('deleteOrder', 'Delete Order')}</span>
                        </button>
                        <Button variant="dark" onClick={() => navigate(`/orders/${id}`)}>{tf('cancel', 'Cancel')}</Button>
                        <Button variant="primary" type="submit" disabled={saving}>
                            <MdSave className="w-4 h-4" />
                            <span>{saving ? tf('saving', 'Saving...') : tf('saveUpdates', 'Save Updates')}</span>
                        </Button>
                    </div>
                </form>
            </Card>

            {isDeleteModalOpen && (
                <div className="fixed inset-0 bg-black/70 backdrop-blur-xs flex items-center justify-center z-50 p-4">
                    <div className="w-full max-w-[420px] bg-bg-modal border border-border-medium rounded-[24px] p-6 shadow-2xl relative">
                        <button type="button" onClick={() => setIsDeleteModalOpen(false)} className="absolute right-4 top-4 p-1.5 rounded-lg bg-bg-secondary border border-border-subtle text-text-muted hover:text-text-main cursor-pointer">
                            <MdClose className="w-5 h-5" />
                        </button>
                        <h3 className="text-lg font-black text-text-main flex items-center gap-2 mb-2 text-left">
                            <MdDelete className="text-color-accent-pink w-5 h-5" /> {tf('deleteOrder', 'Delete Order')}
                        </h3>
                        <p className="text-xs text-text-muted mb-4 font-semibold text-left">
                            {tf('deleteOrderConfirm', 'Are you sure you want to permanently delete the tailoring order record')} <span className="text-text-main font-bold">{orderMeta.orderId}</span>?
                        </p>
                        {deleteError && <span className="text-xs text-color-accent-pink font-bold text-center block mb-4 animate-pulse">{deleteError}</span>}
                        <div className="flex gap-3">
                            <button type="button" onClick={() => setIsDeleteModalOpen(false)} className="flex-1 py-2.5 bg-bg-secondary border border-border-medium text-text-main rounded-xl font-bold text-sm hover:bg-bg-card-hover transition-all cursor-pointer">{tf('cancel', 'Cancel')}</button>
                            <button type="button" onClick={handleDeleteOrder} disabled={deleteLoading} className="flex-1 py-2.5 bg-rose-600 hover:bg-rose-700 text-white-forced rounded-xl font-bold text-sm shadow-lg transition-all cursor-pointer disabled:opacity-50">
                                {deleteLoading ? tf('deleting', 'Deleting...') : tf('deleteOrder', 'Delete Order')}
                            </button>
                        </div>
                    </div>
                </div>
            )}
        </div>
    );
};

export default EditOrder;
