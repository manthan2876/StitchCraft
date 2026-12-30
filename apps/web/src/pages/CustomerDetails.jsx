import React, { useState, useEffect } from 'react';
import { useParams, useNavigate, Link } from 'react-router-dom';
import { api } from '../services/api';
import { formatOrderCode, paiseToRupees, unwrapData } from '../utils/v3Formatters';
import Card from '../components/common/Card';
import {
  MdArrowBack, MdPhone, MdMail, MdLocationOn, MdEdit, MdSave,
  MdAssignmentInd, MdBookmarkBorder, MdClose, MdDelete
} from 'react-icons/md';
import { FaWhatsapp } from 'react-icons/fa';
import { useLanguage } from '../context/LanguageContext';
import { useLocalizedValidators } from '../hooks/useLocalizedValidators';
import { buildGreetingMessage, formatWhatsAppPhone, openWhatsApp } from '../utils/whatsapp';

export const CustomerDetails = () => {
  const { id } = useParams();
  const navigate = useNavigate();
  const { t, language } = useLanguage();
  const { validateMinLength, validatePhone, validateEmail, formatApiError } = useLocalizedValidators();
  const [customer, setCustomer] = useState(null);
  const [loading, setLoading] = useState(true);
  const [activeTab, setActiveTab] = useState('Overview'); // 'Overview', 'Measurements'
  const [isEditingMeasures, setIsEditingMeasures] = useState(false);

  // Edit Profile form states
  const [isEditProfileModalOpen, setIsEditProfileModalOpen] = useState(false);
  const [editName, setEditName] = useState('');
  const [editPhone, setEditPhone] = useState('');
  const [editEmail, setEditEmail] = useState('');
  const [editAddress, setEditAddress] = useState('');
  const [editLoading, setEditLoading] = useState(false);
  const [editError, setEditError] = useState('');
  const [fieldErrors, setFieldErrors] = useState({});

  // Delete Customer states
  const [isDeleteModalOpen, setIsDeleteModalOpen] = useState(false);
  const [deleteLoading, setDeleteLoading] = useState(false);
  const [deleteError, setDeleteError] = useState('');

  // Measurements form states
  const [profileRecord, setProfileRecord] = useState(null);
  const [profileMeasures, setProfileMeasures] = useState({});
  const [catalogFieldNames, setCatalogFieldNames] = useState([]);
  const [otherNotes, setOtherNotes] = useState('');

  const tabs = ['Overview', 'Measurements'];

  // Helper with fallbacks for translations
  const tf = (key, fallback) => {
    const val = t(key);
    return val === key ? fallback : val;
  };

  const fetchCustomerDetails = async () => {
    setLoading(true);
    try {
      const [custRes, measRes, catalogRes] = await Promise.all([
        api.get(`/customers/${id}`),
        api.get(`/customers/${id}/measurements`).catch(() => ({ data: { measurements: [] } })),
        api.get('/garment-types').catch(() => ({ data: { items: [] } })),
      ]);
      const data = unwrapData(custRes);
      const rawCust = data?.customer;
      const cust = rawCust
        ? {
            ...rawCust,
            _id: rawCust.id,
            householdId: rawCust.household_id || null,
            customerId: `CUST-${String(rawCust.id).slice(0, 6).toUpperCase()}`,
          }
        : null;
      const orders = (data?.orders || []).map((o) => {
        const totalPaise = Number(o.total_paise ?? 0);
        const paidPaise = Number(o.paid_paise ?? 0);
        const balancePaise = Number(o.balance_paise ?? 0);
        const code = o.order_code || formatOrderCode(o.order_no);
        return {
          ...o,
          _id: o.id,
          orderId: code,
          orderCode: code,
          customerName: cust?.name || 'Customer',
          date: o.ordered_on || o.created_at,
          price: paiseToRupees(totalPaise),
          status: o.cancelled_at ? 'Cancelled' : 'Pending',
          payment: {
            totalAmount: paiseToRupees(totalPaise),
            paidAmount: paiseToRupees(paidPaise),
            balanceAmount: paiseToRupees(balancePaise),
          },
        };
      });
      const measurements = unwrapData(measRes)?.measurements || [];

      const profileRow = measurements[0] || null;
      setProfileRecord(profileRow);

      // Merge all saved v3 measurement rows (oldest first so latest wins)
      const mergedValues = {};
      [...measurements].reverse().forEach((m) => {
        if (m?.data && typeof m.data === 'object' && !Array.isArray(m.data)) {
          Object.entries(m.data).forEach(([k, v]) => {
            if (v !== undefined && v !== null && String(v).trim() !== '') {
              mergedValues[k] = v;
            }
          });
        }
      });

      const catalogItems = unwrapData(catalogRes)?.items || [];
      const extraFields = [];
      const seen = new Set();
      catalogItems.forEach((item) => {
        (Array.isArray(item?.measurement_fields) ? item.measurement_fields : []).forEach((f) => {
          const clean = String(f || '').trim();
          if (clean && clean !== 'notes' && !seen.has(clean)) {
            seen.add(clean);
            extraFields.push(clean);
          }
        });
      });

      setCatalogFieldNames(extraFields);
      setProfileMeasures(mergedValues);
      setOtherNotes(mergedValues.notes || cust?.notes || '');
      setCustomer({ ...cust, orders, ordersCount: orders.length });
    } catch (err) {
      console.error('Failed to fetch customer details:', err);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchCustomerDetails();
  }, [id]);

  const handleSaveMeasurements = async () => {
    try {
      const cleaned = {};
      Object.entries(profileMeasures || {}).forEach(([k, v]) => {
        if (k === 'notes') return;
        if (v !== undefined && v !== null && String(v).trim() !== '') {
          cleaned[k] = v;
        }
      });
      if (String(otherNotes || '').trim() !== '') {
        cleaned.notes = String(otherNotes).trim();
      }

      let savedProfile = profileRecord;
      if (profileRecord?.id) {
        const res = await api.patch(`/measurements/${profileRecord.id}`, {
          data: cleaned,
        });
        savedProfile = unwrapData(res)?.measurement || profileRecord;
      } else if (Object.keys(cleaned).length > 0) {
        const res = await api.post(`/customers/${id}/measurements`, {
          data: cleaned,
        });
        savedProfile = unwrapData(res)?.measurement || null;
      }

      const custRes = await api.patch(`/customers/${id}`, {
        notes: otherNotes.trim() || null,
      });

      setProfileRecord(savedProfile);
      setProfileMeasures(cleaned);
      const rawUpdated = unwrapData(custRes)?.customer;
      setCustomer((prev) => ({
        ...prev,
        ...rawUpdated,
        _id: rawUpdated?.id || prev?._id,
        householdId: rawUpdated?.household_id || null,
      }));
      setIsEditingMeasures(false);
    } catch (err) {
      console.error('Failed to save measurements:', err);
      alert(err.message || 'Error saving measurements.');
    }
  };

  const handleOpenEditModal = () => {
    if (!customer) return;
    setEditName(customer.name || '');
    setEditPhone(customer.phone || '');
    setEditEmail(customer.email || '');
    setEditAddress(customer.address || '');
    setEditError('');
    setIsEditProfileModalOpen(true);
  };

  const handleEditProfileSubmit = async (e) => {
    e.preventDefault();
    const errs = {};
    const nameErr = validateMinLength(editName, 2, tf('fieldName', 'Full Name'));
    if (nameErr) errs.name = nameErr;
    const phoneErr = validatePhone(editPhone, true);
    if (phoneErr) errs.phone = phoneErr;
    if (editEmail && editEmail.trim()) {
      const emailErr = validateEmail(editEmail, false);
      if (emailErr) errs.email = emailErr;
    }

    if (Object.keys(errs).length > 0) {
      setFieldErrors(errs);
      setEditError(tf('valPleaseFixErrors', 'Please fix the highlighted fields.'));
      return;
    }

    setEditLoading(true);
    setEditError('');
    setFieldErrors({});
    try {
      const res = await api.patch(`/customers/${id}`, {
        name: editName,
        phone: editPhone || null,
        notes: editAddress || null,
      });
      const rawUpdated = unwrapData(res)?.customer;
      setCustomer((prev) => ({
        ...prev,
        ...rawUpdated,
        _id: rawUpdated?.id || prev?._id,
        householdId: rawUpdated?.household_id || null,
      }));
      setIsEditProfileModalOpen(false);
    } catch (err) {
      setEditError(formatApiError(err));
    } finally {
      setEditLoading(false);
    }
  };

  const handleDeleteCustomer = async () => {
    setDeleteLoading(true);
    setDeleteError('');
    try {
      await api.delete(`/customers/${id}`);
      navigate(customer?.householdId ? `/families/${customer.householdId}` : '/families');
    } catch (err) {
      setDeleteError(err.message || 'Failed to delete customer.');
    } finally {
      setDeleteLoading(false);
    }
  };

  if (loading) {
    return <div className="w-full py-12 text-center text-sm text-text-muted">{tf('loadingCustomer', 'Loading customer...')}</div>;
  }

  if (!customer) {
    return (
      <Card className="flex flex-col items-center justify-center py-12 text-center">
        <h4 className="text-sm font-bold text-text-main">{tf('recordNotFound', 'Record Not Found')}</h4>
        <p className="text-xs text-text-muted mt-1 font-semibold">{tf('customerNotFoundDesc', 'Customer details could not be found.')}</p>
        <button onClick={() => navigate('/families')} className="btn-tactile mt-4 cursor-pointer">
          <span className="text-white-forced">Back to Families</span>
        </button>
      </Card>
    );
  }

  const getTabLabel = (tab) => {
    if (tab === 'Overview') return tf('overview', 'Overview');
    if (tab === 'Measurements') return tf('measurements', 'Measurements');
    return tab;
  };

  return (
    <div className="flex flex-col gap-6 select-none max-w-5xl mx-auto text-left">
      <div className="flex items-center justify-between">
        <Link
          to={customer.householdId ? `/families/${customer.householdId}` : '/families'}
          className="flex items-center gap-1.5 text-xs text-text-muted hover:text-text-main font-bold transition-colors"
        >
          <MdArrowBack className="w-4 h-4" />
          <span>{customer.householdId ? 'Back to Family' : 'Back to Families'}</span>
        </Link>
        <div className="flex items-center gap-2">
          <Link
            to={`/new-order?customerId=${customer._id}`}
            className="px-3.5 py-1.5 bg-color-accent-purple hover:bg-color-accent-purple/90 text-white-forced font-bold rounded-xl shadow-lg text-xs cursor-pointer flex items-center gap-1 transition-all"
          >
            <MdBookmarkBorder className="w-3.5 h-3.5 text-white-forced" />
            <span>{tf('newOrderForCustomer', 'Book New Order')}</span>
          </Link>
          <button onClick={handleOpenEditModal} className="px-3.5 py-1.5 bg-bg-secondary hover:bg-bg-card-hover text-text-main border border-border-medium hover:border-color-accent-purple/50 font-bold rounded-xl shadow-lg text-xs cursor-pointer flex items-center gap-1 transition-all">
            <MdEdit className="w-3.5 h-3.5 text-color-accent-purple" />
            <span>{tf('editProfile', 'Edit Profile')}</span>
          </button>
          <button onClick={() => setIsDeleteModalOpen(true)} className="px-3.5 py-1.5 bg-rose-500/10 hover:bg-rose-500/20 text-rose-500 border border-rose-500/20 font-bold rounded-xl shadow-lg text-xs cursor-pointer flex items-center gap-1 transition-all">
            <MdDelete className="w-3.5 h-3.5 text-color-accent-pink" />
            <span>{tf('deleteProfile', 'Delete Profile')}</span>
          </button>
        </div>
      </div>

      <Card className="flex flex-col md:flex-row justify-between items-start md:items-center gap-6">
        <div className="flex items-center gap-4">
          <div className="w-16 h-16 rounded-2xl bg-color-accent-purple/20 text-color-accent-purple flex items-center justify-center font-black text-2xl shadow-inner">
            {customer.name.split(' ').map(n => n[0]).join('').substring(0, 2).toUpperCase()}
          </div>
          <div>
            <h3 className="text-xl font-bold text-text-main tracking-wide">{customer.name}</h3>
            <div className="flex flex-col sm:flex-row sm:items-center gap-2 sm:gap-4 mt-1.5 text-xs text-text-muted">
              <span className="flex items-center gap-1">
                <MdPhone className="w-4 h-4 text-color-accent-purple" /> {customer.phone || 'N/A'}
                {formatWhatsAppPhone(customer.phone) && (
                  <button
                    type="button"
                    onClick={() => openWhatsApp(
                      customer.phone,
                      buildGreetingMessage({ customerName: customer.name, language }),
                    )}
                    className="ml-1.5 p-1 bg-emerald-500/10 hover:bg-emerald-500/20 border border-emerald-500/20 text-emerald-500 rounded-lg transition-all cursor-pointer flex items-center justify-center"
                    title="WhatsApp"
                    aria-label="WhatsApp"
                  >
                    <FaWhatsapp className="w-3.5 h-3.5" />
                  </button>
                )}
              </span>
              {customer.email && (<span className="flex items-center gap-1"><MdMail className="w-4 h-4 text-color-accent-purple" /> {customer.email}</span>)}
              {customer.address && (<span className="flex items-center gap-1"><MdLocationOn className="w-4 h-4 text-color-accent-purple" /> {customer.address}</span>)}
            </div>
          </div>
        </div>
        <div>
          <span className="px-3.5 py-1.5 text-xs font-black bg-bg-secondary text-color-accent-purple rounded-xl border border-border-subtle uppercase tracking-wider">
            ID: {customer.customerId}
          </span>
        </div>
      </Card>

      <Card className="flex items-center gap-2 p-3">
        {tabs.map((tab) => (
          <button
            key={tab}
            onClick={() => { setActiveTab(tab); setIsEditingMeasures(false); }}
            className={`px-4 py-2 text-xs font-bold rounded-xl border transition-all cursor-pointer
              ${activeTab === tab ? 'delivery-active-tab border-color-accent-purple shadow-md' : 'filter-tab-inactive hover:text-text-main'}`}
          >
            <span>{getTabLabel(tab)}</span>
          </button>
        ))}
      </Card>

      {activeTab === 'Overview' && (
        <div className="grid grid-cols-1 md:grid-cols-3 gap-6">
          <Card className="flex items-center gap-4 py-4 px-6 border-l-4 border-l-purple-500">
            <div className="w-12 h-12 rounded-xl bg-purple-500/10 flex items-center justify-center text-purple-500">
              <MdAssignmentInd className="w-6 h-6" />
            </div>
            <div>
              <span className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('totalJobs', 'Total Jobs')}</span>
              <h3 className="text-xl font-black text-text-main mt-0.5">{customer.ordersCount || 0}</h3>
            </div>
          </Card>

          <Card className="md:col-span-3 flex flex-col gap-4">
            <h3 className="text-base font-bold text-text-main tracking-wide">{tf('clientSummary', 'Client Summary')}</h3>
            <p className="text-sm text-text-muted leading-relaxed">
              {tf('customerProfileRecord', 'Customer profile record for {name}.').replace('{name}', customer.name)}
            </p>
            <div className="bg-bg-secondary p-4 rounded-xl border border-border-subtle mt-2 flex flex-col gap-2">
              <span className="text-xs font-bold text-text-main uppercase tracking-wider">{tf('clientProfileContacts', 'Client Contacts')}</span>
              <div className="grid grid-cols-1 md:grid-cols-2 gap-4 text-xs font-semibold text-text-muted mt-1">
                <div>{t('fullName').replace(' *', '')}: <span className="text-text-main">{customer.name}</span></div>
                <div>{tf('contactPhone', 'Contact Phone')}: <span className="text-text-main">{customer.phone}</span></div>
                <div>{t('emailAddress')}: <span className="text-text-main">{customer.email || 'N/A'}</span></div>
                <div>{t('address')}: <span className="text-text-main">{customer.address || 'N/A'}</span></div>
              </div>
            </div>
          </Card>
        </div>
      )}

      {activeTab === 'Measurements' && (
        <Card className="flex flex-col gap-6">
          <div className="flex items-center justify-between border-b border-border-subtle pb-4">
            <div>
              <h3 className="text-base font-bold text-text-main tracking-wide">{tf('anatomicalCard', 'Anatomical Card')}</h3>
              <p className="text-xs text-text-muted mt-0.5">{tf('anatomicalSub', 'Manage sizing settings and specifications')}</p>
            </div>
            {!isEditingMeasures ? (
              <button onClick={() => setIsEditingMeasures(true)} className="btn-tactile-dark flex items-center gap-1.5 cursor-pointer text-xs">
                <MdEdit className="w-4 h-4 text-color-accent-purple" />
                <span>{tf('updateMeasures', 'Update Measurements')}</span>
              </button>
            ) : (
              <button onClick={handleSaveMeasurements} className="btn-tactile flex items-center gap-1.5 cursor-pointer text-xs">
                <MdSave className="w-4 h-4 text-white-forced" />
                <span className="text-white-forced">{tf('saveParameters', 'Save Parameters')}</span>
              </button>
            )}
          </div>
          {(() => {
            const defaultFields = [
              'chest', 'waist', 'hips', 'shoulder', 'sleeves', 'neck',
              'frontNeck', 'backNeck', 'length', 'lehengaLength', 'choliLength',
              'inseam', 'thigh', 'rise', 'bottom',
            ];
            const allFields = [];
            const seenFields = new Set();
            [...defaultFields, ...catalogFieldNames, ...Object.keys(profileMeasures || {})].forEach((f) => {
              const clean = String(f || '').trim();
              if (clean && clean !== 'notes' && !seenFields.has(clean)) {
                seenFields.add(clean);
                allFields.push(clean);
              }
            });

            return (
              <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5 gap-3 mt-2">
                {allFields.map((field) => {
                  const val = profileMeasures[field];
                  return (
                    <div key={`m-${field}`} className="bg-bg-secondary p-3.5 rounded-xl border border-border-subtle flex flex-col gap-1 items-center">
                      <span className="text-[10px] font-bold text-text-muted uppercase tracking-wider text-center">{tf(field, field)}</span>
                      {isEditingMeasures ? (
                        <input
                          type="number"
                          step="0.1"
                          min="0"
                          max="200"
                          value={val ?? ''}
                          onChange={(e) => {
                            const raw = e.target.value;
                            setProfileMeasures((prev) => ({
                              ...prev,
                              [field]: raw === '' ? '' : Number(raw),
                            }));
                          }}
                          className="w-20 bg-bg-input text-center text-text-main border border-border-medium rounded-md py-0.5 outline-none focus:border-color-accent-purple text-sm font-black mt-1"
                        />
                      ) : (
                        <span className="text-base font-black text-text-main">
                          {val !== undefined && val !== null && String(val).trim() !== '' ? `${val}"` : '-'}
                        </span>
                      )}
                    </div>
                  );
                })}
              </div>
            );
          })()}
          <div className="flex flex-col gap-2 mt-4 text-left">
            <span className="text-xs font-bold text-color-accent-purple flex items-center gap-1 uppercase tracking-wider">
              <MdBookmarkBorder /> {tf('specialSewingNotes', 'Special Sewing Notes')}
            </span>
            {isEditingMeasures ? (
              <textarea value={otherNotes} onChange={(e) => setOtherNotes(e.target.value)} placeholder={tf('specialNotesPlaceholder', 'Write notes here...')} className="w-full bg-bg-input border border-border-medium rounded-xl px-4 py-3 text-sm text-text-main placeholder:text-text-muted/50 outline-none focus:border-color-accent-purple transition-all font-medium mt-1 min-h-[80px]" />
            ) : (
              <div className="bg-bg-secondary p-4 rounded-xl border border-border-subtle mt-1">
                <p className="text-sm text-text-main opacity-80 italic">{otherNotes ? `"${otherNotes}"` : t('noRecords')}</p>
              </div>
            )}
          </div>
        </Card>
      )}

      {isEditProfileModalOpen && (
        <div className="fixed inset-0 bg-black/70 backdrop-blur-xs flex items-center justify-center z-50 p-4">
          <div className="w-full max-w-[440px] bg-bg-modal border border-border-medium rounded-[24px] p-6 shadow-2xl relative text-left">
            <button onClick={() => setIsEditProfileModalOpen(false)} className="absolute right-4 top-4 p-1.5 rounded-lg bg-bg-secondary border border-border-subtle text-text-muted hover:text-text-main cursor-pointer">
              <MdClose className="w-5 h-5" />
            </button>
            <h3 className="text-lg font-black text-text-main flex items-center gap-2 mb-1"><MdEdit className="text-color-accent-purple w-5 h-5" />{tf('editProfile', 'Edit Profile')}</h3>
            <p className="text-xs text-text-muted mb-5 font-semibold">{tf('editClientProfileSub', 'Update customer contact information details.')}</p>
            <form onSubmit={handleEditProfileSubmit} noValidate className="flex flex-col gap-4">
              <div className="flex flex-col gap-1">
                <label htmlFor="edit-customer-name" className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{t('fullName')} <span aria-hidden="true" className="text-color-accent-pink">*</span></label>
                <input
                  id="edit-customer-name"
                  type="text"
                  required
                  value={editName}
                  onChange={e => { setEditName(e.target.value); setEditError(''); setFieldErrors(prev => ({ ...prev, name: '' })); }}
                  placeholder={t('fullName')}
                  className={`w-full px-4 py-2.5 bg-bg-input border rounded-xl text-text-main outline-none text-sm transition-all placeholder:text-text-muted/50
                    ${fieldErrors.name ? 'border-color-accent-pink' : 'border-border-medium focus:border-color-accent-purple'}`}
                />
                {fieldErrors.name && <span className="text-[11px] text-color-accent-pink font-semibold">{fieldErrors.name}</span>}
              </div>

              <div className="flex flex-col gap-1">
                <label htmlFor="edit-customer-phone" className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('phoneNumber', 'Phone Number')} <span aria-hidden="true" className="text-color-accent-pink">*</span></label>
                <input
                  id="edit-customer-phone"
                  type="tel"
                  required
                  value={editPhone}
                  onChange={e => { setEditPhone(e.target.value); setEditError(''); setFieldErrors(prev => ({ ...prev, phone: '' })); }}
                  placeholder={tf('contactPhone', 'Contact Phone (10 digits)')}
                  className={`w-full px-4 py-2.5 bg-bg-input border rounded-xl text-text-main outline-none text-sm transition-all placeholder:text-text-muted/50
                    ${fieldErrors.phone ? 'border-color-accent-pink' : 'border-border-medium focus:border-color-accent-purple'}`}
                />
                {fieldErrors.phone && <span className="text-[11px] text-color-accent-pink font-semibold">{fieldErrors.phone}</span>}
              </div>

              <div className="flex flex-col gap-1">
                <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{t('emailAddress')}</label>
                <input
                  type="email"
                  value={editEmail}
                  onChange={e => { setEditEmail(e.target.value); setEditError(''); setFieldErrors(prev => ({ ...prev, email: '' })); }}
                  placeholder={t('emailAddress')}
                  className={`w-full px-4 py-2.5 bg-bg-input border rounded-xl text-text-main outline-none text-sm transition-all placeholder:text-text-muted/50
                    ${fieldErrors.email ? 'border-color-accent-pink' : 'border-border-medium focus:border-color-accent-purple'}`}
                />
                {fieldErrors.email && <span className="text-[11px] text-color-accent-pink font-semibold">{fieldErrors.email}</span>}
              </div>

              <div className="flex flex-col gap-1">
                <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{t('address')}</label>
                <input
                  type="text"
                  value={editAddress}
                  onChange={e => setEditAddress(e.target.value)}
                  placeholder={t('address')}
                  className="w-full px-4 py-2.5 bg-bg-input border border-border-medium rounded-xl text-text-main outline-none focus:border-color-accent-purple text-sm transition-all placeholder:text-text-muted/50"
                />
              </div>
              {editError && <span className="text-xs text-color-accent-pink font-bold text-center animate-pulse">{editError}</span>}
              <div className="flex gap-3 mt-2">
                <button type="button" onClick={() => setIsEditProfileModalOpen(false)} className="flex-1 py-2.5 bg-bg-secondary border border-border-medium text-text-main rounded-xl font-bold text-sm hover:bg-bg-card-hover transition-all cursor-pointer">{t('cancel')}</button>
                <button type="submit" disabled={editLoading} className="flex-1 py-2.5 bg-color-accent-purple text-white-forced rounded-xl font-bold text-sm shadow-lg shadow-color-accent-purple/20 hover:bg-color-accent-purple/90 transition-all cursor-pointer disabled:opacity-50">{t('save')}</button>
              </div>
            </form>
          </div>
        </div>
      )}

      {isDeleteModalOpen && (
        <div className="fixed inset-0 bg-black/70 backdrop-blur-xs flex items-center justify-center z-50 p-4">
          <div className="w-full max-w-[420px] bg-bg-modal border border-border-medium rounded-[24px] p-6 shadow-2xl relative text-left">
            <button onClick={() => setIsDeleteModalOpen(false)} className="absolute right-4 top-4 p-1.5 rounded-lg bg-bg-secondary border border-border-subtle text-text-muted hover:text-text-main cursor-pointer"><MdClose className="w-5 h-5" /></button>
            <h3 className="text-lg font-black text-text-main flex items-center gap-2 mb-2"><MdDelete className="text-color-accent-pink w-5 h-5" />{tf('deleteCustomerConfirmTitle', 'Delete Customer Profile')}</h3>
            <p className="text-xs text-text-muted mb-4 font-semibold">{tf('deleteCustomerConfirmDesc', 'Are you sure you want to delete profile for {name}?').replace('{name}', customer.name)}</p>
            {deleteError && <span className="text-xs text-color-accent-pink font-bold text-center block mb-4 animate-pulse">{deleteError}</span>}
            <div className="flex gap-3">
              <button type="button" onClick={() => setIsDeleteModalOpen(false)} className="flex-1 py-2.5 bg-bg-secondary border border-border-medium text-text-main rounded-xl font-bold text-sm hover:bg-bg-card-hover transition-all cursor-pointer">{t('cancel')}</button>
              <button onClick={handleDeleteCustomer} disabled={deleteLoading} className="flex-1 py-2.5 bg-rose-600 hover:bg-rose-700 text-white-forced rounded-xl font-bold text-sm shadow-lg shadow-rose-950/20 transition-all cursor-pointer disabled:opacity-50">{tf('deleteProfile', 'Delete Profile')}</button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};

export default CustomerDetails;
