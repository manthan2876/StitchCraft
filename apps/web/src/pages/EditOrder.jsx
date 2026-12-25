/* src/pages/EditOrder.jsx */
import React, { useState, useEffect } from 'react';
import { useParams, useNavigate, Link } from 'react-router-dom';
import { useLanguage } from '../context/LanguageContext';
import { api } from '../services/api';
import { normalizeOrder, rupeesToPaise, unwrapData } from '../services/v1Adapters';
import Card from '../components/common/Card';
import Button from '../components/common/Button';
import InputField from '../components/common/InputField';
import { MdArrowBack, MdSave, MdDelete, MdClose, MdContentCut } from 'react-icons/md';
import { validateNumber, validateDate } from '../utils/formValidators';

export const EditOrder = () => {
    const { id } = useParams();
    const navigate = useNavigate();
    const { t } = useLanguage();
    const [loading, setLoading] = useState(true);
    const [saving, setSaving] = useState(false);
    const [error, setError] = useState('');
    const [fieldErrors, setFieldErrors] = useState({});

    const [isDeleteModalOpen, setIsDeleteModalOpen] = useState(false);
    const [deleteLoading, setDeleteLoading] = useState(false);
    const [deleteError, setDeleteError] = useState('');

    const [formData, setFormData] = useState({
        orderId: '', customerName: '', apparelType: '', status: 'Pending',
        deliveryDate: '', price: '', fabric: '', needsAster: false,
        asterQuantity: '', asterInventoryItem: '', asterSellingPrice: ''
    });

    const [inventoryItems, setInventoryItems] = useState([]);

    // Helper with fallbacks for translations
    const tf = (key, fallback) => {
        const val = t(key);
        return val === key ? fallback : val;
    };

    const [orderVersion, setOrderVersion] = useState(null);
    const [primaryGarment, setPrimaryGarment] = useState(null);

    useEffect(() => {
        setInventoryItems([]);
    }, []);

    const statusList = ['Pending', 'Stitching', 'Ready', 'Delivered', 'Cancelled'];

    useEffect(() => {
        const fetchOrder = async () => {
            try {
                const res = await api.get(`/orders/${id}`);
                const data = unwrapData(res);
                const normalized = normalizeOrder(data?.order, {
                    garments: data?.garments || [],
                    payments: data?.payments || [],
                    balancePaise: data?.balancePaise,
                });
                const g = normalized?.garments?.[0] || null;
                setOrderVersion(normalized?.version ?? null);
                setPrimaryGarment(g);
                setFormData({
                    orderId: normalized.orderId,
                    customerName: normalized.customerName,
                    apparelType: normalized.apparelType,
                    status: normalized.status,
                    deliveryDate: normalized.deliveryDate ? new Date(normalized.deliveryDate).toISOString().split('T')[0] : '',
                    price: normalized.price,
                    fabric: '',
                    needsAster: Boolean(g?.liningPaise > 0),
                    asterQuantity: '',
                    asterInventoryItem: '',
                    asterSellingPrice: g?.liningPaise > 0 ? String(g.liningPaise / 100) : ''
                });
            } catch (err) {
                console.error(err);
                setError(tf('failedLoadOrder', 'Failed to load order details.'));
            } finally {
                setLoading(false);
            }
        };
        fetchOrder();
    }, [id]);

    const handleSubmit = async (e) => {
        e.preventDefault();
        setError('');
        setFieldErrors({});

        const errs = {};
        const priceErr = validateNumber(formData.price, 'Total Order Value', { allowZero: false });
        if (priceErr) errs.price = priceErr;

        const dateErr = validateDate(formData.deliveryDate, 'Delivery date');
        if (dateErr) errs.deliveryDate = dateErr;

        if (formData.needsAster) {
            const spErr = validateNumber(formData.asterSellingPrice, 'Lining charge', { allowZero: true });
            if (spErr) errs.asterSellingPrice = spErr;
        }

        if (Object.keys(errs).length > 0) {
            setFieldErrors(errs);
            setError(tf('fixFormErrors', 'Please fix the errors indicated below.'));
            return;
        }

        setSaving(true);
        try {
             const prevLiningPaise = Number(primaryGarment?.liningPaise || 0);
             const newLiningPaise = formData.needsAster ? rupeesToPaise(parseFloat(formData.asterSellingPrice) || 0) : 0;
             const liningDeltaPaise = newLiningPaise - prevLiningPaise;
             const nextTotalPaise = Math.max(0, rupeesToPaise(Number(formData.price)) + liningDeltaPaise);

             await api.patch(`/orders/${id}`, {
                 totalPaise: nextTotalPaise,
                 version: orderVersion,
             });
             if (primaryGarment) {
                 await api.patch(`/garments/${primaryGarment.id}`, {
                     status: String(formData.status).toLowerCase(),
                     dueDate: formData.deliveryDate,
                     liningPaise: newLiningPaise,
                     version: primaryGarment.version,
                 });
             }
            navigate('/orders');
        } catch (err) {
            setError(err.message || tf('failedUpdateOrder', 'Failed to update order.'));
            setSaving(false);
        }
    };

    const handleDeleteOrder = async () => {
        setDeleteLoading(true); setDeleteError('');
        try {
            await api.delete(`/orders/${id}`, { version: orderVersion });
            navigate('/orders');
        } catch (err) { setDeleteError(err.message || tf('failedDeleteOrder', 'Failed to delete order.')); }
        finally { setDeleteLoading(false); }
    };

    if (loading) return <div className="p-8 text-center text-text-muted text-sm">{tf('syncing', 'Syncing...')}</div>;

    return (
        <div className="flex flex-col gap-6 select-none max-w-3xl mx-auto text-left">
            <div className="flex items-center justify-between">
                <Link to="/orders" className="flex items-center gap-1.5 text-xs text-text-muted hover:text-text-main font-bold transition-colors">
                    <MdArrowBack className="w-4 h-4" />
                    <span>{tf('backToOrders', 'Back to Orders')}</span>
                </Link>
            </div>

            <Card className="flex flex-col gap-6">
                <div className="border-b border-border-subtle pb-4">
                    <h2 className="text-xl font-bold text-text-main tracking-wide">{tf('editOrder', 'Edit Order')}: <span className="text-color-accent-purple">{formData.orderId}</span></h2>
                    <p className="text-xs text-text-muted mt-0.5 font-semibold">
                        {tf('editOrderSub', 'Update project details for')} {formData.customerName}'s {formData.apparelType ? tf('apparel' + formData.apparelType, formData.apparelType) : '—'}
                    </p>
                </div>

                <form onSubmit={handleSubmit} className="flex flex-col gap-6">
                    <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
                        <div className="flex flex-col gap-1.5">
                            <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('customerName', 'Customer Name')}</label>
                            <div className="px-4 py-3 bg-bg-primary/50 border border-border-subtle rounded-xl text-text-main/50 text-sm font-semibold cursor-not-allowed">
                                {formData.customerName}
                            </div>
                        </div>

                        <div className="flex flex-col gap-1.5">
                            <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('apparelCategory', 'Apparel Category')}</label>
                            <div className="px-4 py-3 bg-bg-primary/50 border border-border-subtle rounded-xl text-text-main/50 text-sm font-semibold cursor-not-allowed">
                                {formData.apparelType ? tf('apparel' + formData.apparelType, formData.apparelType) : '—'}
                            </div>
                        </div>

                        <InputField
                            label={tf('totalOrderValue', 'Total Order Value')}
                            type="number"
                            value={formData.price}
                            onChange={(e) => { setFormData({ ...formData, price: e.target.value }); setFieldErrors(prev => ({ ...prev, price: '' })); }}
                            required
                            error={fieldErrors.price}
                        />
                        <InputField
                            label={tf('deliveryDeadline', 'Delivery Deadline')}
                            type="date"
                            value={formData.deliveryDate}
                            onChange={(e) => { setFormData({ ...formData, deliveryDate: e.target.value }); setFieldErrors(prev => ({ ...prev, deliveryDate: '' })); }}
                            required
                            error={fieldErrors.deliveryDate}
                        />
                        <InputField label={tf('fabricDetails', 'Fabric Details')} type="text" placeholder={tf('fabricDetailsPlaceholder', 'e.g. Silk blend, provided by customer')} value={formData.fabric} onChange={(e) => setFormData({ ...formData, fabric: e.target.value })} />

                        <div className="flex flex-col gap-1.5">
                            <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('productionStatus', 'Production Status')}</label>
                            <select
                                value={formData.status}
                                onChange={(e) => setFormData({ ...formData, status: e.target.value })}
                                className="w-full px-4 py-3 bg-bg-input border border-border-medium rounded-xl text-text-main outline-none focus:border-color-accent-purple transition-all font-bold cursor-pointer text-sm"
                            >
                                {statusList.map(s => <option key={s} value={s} className="bg-bg-card text-text-main">{tf('status' + s, s)}</option>)}
                            </select>
                        </div>

                        {/* Needs Aster toggle */}
                        <div className="flex items-center justify-between bg-bg-secondary border border-border-subtle rounded-xl px-4 py-3">
                          <div>
                            <p className="text-sm font-bold text-text-main">{tf('addAster', 'Lining Needed (Aster)')}</p>
                            <p className="text-[10px] text-text-muted mt-0.5">{tf('addAsterDesc', 'Requires extra inner lining material')}</p>
                          </div>
                          <button
                            type="button"
                            onClick={() => setFormData(prev => ({
                                ...prev,
                                needsAster: !prev.needsAster,
                                asterQuantity: prev.needsAster ? '' : prev.asterQuantity,
                                asterInventoryItem: prev.needsAster ? '' : prev.asterInventoryItem,
                                asterSellingPrice: prev.needsAster ? '' : prev.asterSellingPrice
                            }))}
                            className={`w-11 h-6 rounded-full border-2 transition-all cursor-pointer relative ${
                              formData.needsAster
                                ? 'bg-color-accent-purple border-color-accent-purple'
                                : 'bg-bg-hover border-border-medium'
                              }`}
                          >
                            <span className={`absolute top-0.5 w-4 h-4 rounded-full bg-white transition-all ${
                              formData.needsAster ? 'left-[calc(100%-18px)]' : 'left-0.5'
                              }`} />
                          </button>
                        </div>

                        {/* Lining charge — simplified to match stitchcraft_v2 lining_paise */}
                        {formData.needsAster && (
                          <div className="flex flex-col gap-3 bg-color-accent-purple/5 border border-color-accent-purple/20 rounded-xl p-4 md:col-span-2">
                            <p className="text-[10px] font-extrabold text-color-accent-purple uppercase tracking-wider">{tf('astarLiningDetails', 'Astar / Lining Details')}</p>
                            <InputField
                              label={tf('liningSellingPriceLabel', 'Lining Charge (₹)')}
                              type="number"
                              min="0"
                              value={formData.asterSellingPrice}
                              onChange={(e) => { setFormData({ ...formData, asterSellingPrice: e.target.value }); setFieldErrors(prev => ({ ...prev, asterSellingPrice: '' })); }}
                              placeholder={tf('liningSellingPricePlaceholder', 'e.g. 150')}
                              error={fieldErrors.asterSellingPrice}
                            />
                          </div>
                        )}
                    </div>

                    {error && <p className="text-xs text-color-accent-pink font-bold text-center animate-pulse">{error}</p>}

                    <div className="flex justify-end gap-3 mt-4 border-t border-border-subtle pt-6 w-full">
                        <button type="button" onClick={() => setIsDeleteModalOpen(true)} className="mr-auto px-4 py-2 bg-rose-500/10 border border-rose-500/20 text-rose-500 rounded-xl text-xs font-bold hover:bg-rose-500/20 active:scale-98 transition-all cursor-pointer flex items-center gap-1.5">
                            <MdDelete className="w-4 h-4 text-color-accent-pink" />
                            <span>{tf('deleteOrder', 'Delete Order')}</span>
                        </button>
                        <Button variant="dark" onClick={() => navigate(-1)}>{tf('cancel', 'Cancel')}</Button>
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
                            {tf('deleteOrderConfirm', 'Are you sure you want to permanently delete the tailoring order record')} <span className="text-text-main font-bold">{formData.orderId}</span>?
                        </p>
                        {deleteError && <span className="text-xs text-color-accent-pink font-bold text-center block mb-4 animate-pulse">{deleteError}</span>}
                        <div className="flex gap-3">
                            <button type="button" onClick={() => setIsDeleteModalOpen(false)} className="flex-1 py-2.5 bg-bg-secondary border border-border-medium text-text-main rounded-xl font-bold text-sm hover:bg-bg-card-hover transition-all cursor-pointer">{tf('cancel', 'Cancel')}</button>
                            <button type="button" onClick={handleDeleteOrder} disabled={deleteLoading} className="flex-1 py-2.5 bg-rose-600 hover:bg-rose-700 text-white-forced rounded-xl font-bold text-sm shadow-lg transition-all cursor-pointer disabled:opacity-50">
                                {deleteLoading ? tf('saving', 'Saving...') : tf('deleteOrder', 'Delete Order')}
                            </button>
                        </div>
                    </div>
                </div>
            )}
        </div>
    );
};

export default EditOrder;
