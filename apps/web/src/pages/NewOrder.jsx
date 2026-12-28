/* src/pages/NewOrder.jsx */
import React, { useRef } from 'react';
import { useNavigate } from 'react-router-dom';
import { useLanguage } from '../context/LanguageContext';
import Card from '../components/common/Card';
import Dropdown from '../components/common/Dropdown';
import DatePicker from '../components/common/DatePicker';
import Button from '../components/common/Button';
import InputField from '../components/common/InputField';
import MeasurementForm from '../components/specific/MeasurementForm';
import { GiSewingNeedle } from 'react-icons/gi';
import {
  MdCamera, MdPhotoLibrary, MdClose, MdCheckCircle,
  MdStraighten, MdContentCut, MdAdd
} from 'react-icons/md';
import { useNewOrder } from '../features/orders/hooks/useNewOrder';

export const NewOrder = () => {
  const navigate = useNavigate();
  const { t } = useLanguage();
  const cameraInputRef = useRef(null);
  const fileInputRef = useRef(null);

  const tf = (key, fallback) => {
    const val = t(key);
    return val === key ? fallback : val;
  };

  const {
    rawCustomers,
    catalogItems,
    inventoryItems,
    needsAster,
    setNeedsAster,
    asterQuantity,
    setAsterQuantity,
    asterInventoryItem,
    setAsterInventoryItem,
    asterSellingPrice,
    setAsterSellingPrice,
    measurementType,
    setMeasurementType,
    maapPhoto,
    setMaapPhoto,
    maapPhotoError,
    setMaapPhotoError,
    custMode,
    setCustMode,
    selectedCustomerId,
    setSelectedCustomerId,
    newCustName,
    setNewCustName,
    newCustPhone,
    setNewCustPhone,
    apparelType,
    items,
    addItem,
    removeItem,
    updateItem,
    deliveryDate,
    setDeliveryDate,
    totalAmount,
    setTotalAmount,
    advancePaid,
    setAdvancePaid,
    measurements,
    setMeasurements,
    submitLoading,
    submitError,
    fieldErrors,
    handleApparelTypeChange,
    handlePhotoCapture,
    handleSubmit,
    calculatedDue,
  } = useNewOrder(tf);

  return (
    <form onSubmit={handleSubmit} noValidate className="flex flex-col gap-8 select-none text-left">
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-8">
        {/* ── Left: Order Info ── */}
        <div className="lg:col-span-1 flex flex-col gap-6">
          <Card className="flex flex-col gap-6">
            <div>
              <h3 className="text-lg font-bold text-text-main tracking-wide">{tf('clientSettings', 'Client Settings')}</h3>
              <p className="text-xs text-text-muted mt-0.5">{tf('customerSub', 'Select existing or create a temporary booking client profile')}</p>
            </div>

            {/* Customer Mode Toggle */}
            <div className="flex bg-bg-secondary p-1.5 rounded-xl border border-border-subtle">
              <button type="button" onClick={() => setCustMode('select')}
                className={`flex-1 py-2 text-xs font-bold rounded-lg transition-all cursor-pointer
                  ${custMode === 'select' ? 'bg-color-accent-purple text-white-forced shadow-md' : 'text-text-muted hover:text-text-main'}`}>
                {tf('existingClient', 'Existing Client')}
              </button>
              <button type="button" onClick={() => setCustMode('new')}
                className={`flex-1 py-2 text-xs font-bold rounded-lg transition-all cursor-pointer
                  ${custMode === 'new' ? 'bg-color-accent-purple text-white-forced shadow-md' : 'text-text-muted hover:text-text-main'}`}>
                {tf('newProfile', 'New Profile')}
              </button>
            </div>

            {custMode === 'select' ? (
              <div className="flex flex-col gap-2">
                <label className="text-sm font-medium text-text-muted">{tf('selectCustomer', 'Select Customer')}</label>
                <Dropdown
                  value={selectedCustomerId}
                  onChange={(val) => setSelectedCustomerId(val)}
                  placeholder={`-- ${tf('selectCustomer', 'Select Customer')} --`}
                  searchable={rawCustomers.length >= 6}
                  searchPlaceholder={tf('searchCustomerPlaceholder', 'Search by name or phone...')}
                  triggerClassName={fieldErrors?.selectedCustomerId ? '!border-color-accent-pink' : ''}
                  options={rawCustomers.map((c) => ({
                    value: c._id,
                    label: c.name,
                    sublabel: c.phone,
                  }))}
                />
                {fieldErrors?.selectedCustomerId && <span className="text-[11px] text-color-accent-pink font-semibold">{fieldErrors.selectedCustomerId}</span>}
              </div>
            ) : (
              <div className="flex flex-col gap-4">
                <InputField
                  label={tf('customerName', 'Customer Name')}
                  value={newCustName}
                  onChange={(e) => setNewCustName(e.target.value)}
                  placeholder="e.g. Anand Sharma"
                  required={custMode === 'new'}
                  error={fieldErrors?.newCustName}
                />
                <InputField
                  label={tf('contactPhone', 'Contact Phone')}
                  type="tel"
                  value={newCustPhone}
                  onChange={(e) => setNewCustPhone(e.target.value)}
                  placeholder="e.g. 9876543210 (10 digits)"
                  required={custMode === 'new'}
                  error={fieldErrors?.newCustPhone}
                />
              </div>
            )}

            <div className="h-[1px] bg-border-subtle" />

            <div className="flex flex-col gap-4">
              {/* Garments in Order */}
              <div className="flex flex-col gap-3">
                <div className="flex items-center justify-between">
                  <label className="text-sm font-bold text-text-main">{tf('orderItems', 'Garments in Order')}</label>
                  <button
                    type="button"
                    onClick={addItem}
                    className="flex items-center gap-1 text-xs font-bold text-color-accent-purple hover:underline cursor-pointer"
                  >
                    <MdAdd className="w-3.5 h-3.5" />
                    <span>{tf('addGarment', 'Add Garment')}</span>
                  </button>
                </div>

                <div className="flex flex-col gap-2.5">
                  {items.map((item, index) => (
                    <div key={item.id} className="p-3 bg-bg-secondary border border-border-subtle rounded-xl flex flex-col gap-2">
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-[10px] font-black uppercase tracking-wider text-text-muted">{tf('itemLabel', 'Item')} #{index + 1}</span>
                        {items.length > 1 && (
                          <button
                            type="button"
                            onClick={() => removeItem(item.id)}
                            className="text-text-muted hover:text-rose-500 p-1 cursor-pointer"
                          >
                            <MdClose className="w-3.5 h-3.5" />
                          </button>
                        )}
                      </div>
                      <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                        <Dropdown
                          value={item.apparelType}
                          size="sm"
                          placeholder={tf('selectGarment', 'Select garment...')}
                          searchPlaceholder={tf('search', 'Search...')}
                          onChange={(val) => {
                            updateItem(item.id, 'apparelType', val);
                            if (index === 0) handleApparelTypeChange({ target: { value: val } });
                          }}
                          options={(catalogItems || []).map((c) => ({
                            value: c.name,
                            label: c.name,
                          }))}
                        />
                        <div className="flex gap-1.5 min-w-0">
                          <input
                            type="number"
                            min="1"
                            placeholder={tf('qty', 'Qty')}
                            value={item.quantity}
                            onChange={(e) => updateItem(item.id, 'quantity', e.target.value)}
                            className="w-16 shrink-0 px-2 py-2 bg-bg-input border border-border-medium rounded-lg text-text-main text-xs font-semibold text-center outline-none focus:border-color-accent-purple"
                          />
                          <input
                            type="number"
                            min="0"
                            placeholder={tf('price', '₹ Price')}
                            value={item.price}
                            onChange={(e) => updateItem(item.id, 'price', e.target.value)}
                            className="flex-1 min-w-0 w-full px-2.5 py-2 bg-bg-input border border-border-medium rounded-lg text-text-main text-xs font-semibold outline-none focus:border-color-accent-purple"
                          />
                        </div>
                      </div>
                      <input
                        type="text"
                        placeholder={tf('fabricDetailsOptional', 'Fabric details (optional)')}
                        value={item.fabric || ''}
                        onChange={(e) => updateItem(item.id, 'fabric', e.target.value)}
                        className="w-full px-2.5 py-1.5 bg-bg-input border border-border-subtle rounded-lg text-text-main text-[11px] outline-none focus:border-color-accent-purple"
                      />

                      {/* Per-garment lining (Aster) toggle */}
                      <div className="flex items-center justify-between pt-1.5 border-t border-border-subtle/60">
                        <div>
                          <p className="text-[11px] font-bold text-text-main">{tf('addAster', 'Lining Needed (Astar)')}</p>
                        </div>
                        <button
                          type="button"
                          onClick={() => updateItem(item.id, 'needsAster', !item.needsAster)}
                          className={`w-9 h-5 rounded-full border-2 transition-all cursor-pointer relative ${
                            item.needsAster
                              ? 'bg-color-accent-purple border-color-accent-purple'
                              : 'bg-bg-hover border-border-medium'
                          }`}
                        >
                          <span className={`absolute top-0.5 w-3 h-3 rounded-full bg-white transition-all ${
                            item.needsAster ? 'left-[calc(100%-14px)]' : 'left-0.5'
                          }`} />
                        </button>
                      </div>

                      {item.needsAster && (
                        <div className="bg-color-accent-purple/5 border border-color-accent-purple/20 rounded-lg p-2.5">
                          <InputField
                            label={tf('liningSellingPriceLabel', 'Lining Charge (₹)')}
                            type="number"
                            min="0"
                            value={item.asterSellingPrice || ''}
                            onChange={(e) => updateItem(item.id, 'asterSellingPrice', e.target.value)}
                            placeholder={tf('liningSellingPricePlaceholder', 'e.g. 150')}
                            error={fieldErrors?.[`items.${index}.asterSellingPrice`]}
                          />
                        </div>
                      )}
                    </div>
                  ))}
                </div>
              </div>

              <DatePicker
                label={tf('deliveryDeadline', 'Delivery Deadline')}
                value={deliveryDate}
                onChange={(val) => setDeliveryDate(val)}
                required
                error={fieldErrors?.deliveryDate}
              />
            </div>

            <div className="h-[1px] bg-border-subtle" />

            {/* Payment */}
            <div className="flex flex-col gap-4">
              <InputField
                label={tf('totalOrderValue', 'Total Order Value')}
                type="number"
                value={totalAmount}
                onChange={(e) => setTotalAmount(e.target.value)}
                placeholder="e.g. 15000"
                required
                error={fieldErrors?.totalAmount}
              />
              <InputField
                label={tf('advancePayment', 'Advance Payment')}
                type="number"
                value={advancePaid}
                onChange={(e) => setAdvancePaid(e.target.value)}
                placeholder="e.g. 5000"
                error={fieldErrors?.advancePaid}
              />
              <div className="bg-bg-secondary p-4 rounded-xl border border-border-subtle flex items-center justify-between">
                <span className="text-xs font-bold text-text-muted uppercase tracking-wider">{tf('remainingDues', 'Remaining Dues')}:</span>
                <span className={`text-lg font-black ${calculatedDue > 0 ? 'text-color-accent-pink' : 'text-color-accent-emerald'}`}>
                  ₹{calculatedDue.toLocaleString('en-IN')}
                </span>
              </div>
            </div>
          </Card>
        </div>

        {/* ── Right: Measurement Type ── */}
        <div className="lg:col-span-2 flex flex-col gap-6">
          <Card className="flex flex-col gap-6">
            <div>
              <h3 className="text-lg font-bold text-text-main tracking-wide">{tf('measurementOrMaapTitle', 'Measurement / Maap')}</h3>
              <p className="text-xs text-text-muted mt-0.5">{tf('chooseMeasurementMode', 'Choose how measurements are handled for this order')}</p>
            </div>

            <div className="grid grid-cols-2 gap-3">
              {/* Maap card */}
              <button type="button" onClick={() => { setMeasurementType('Maap'); setMaapPhotoError(''); }}
                className={`flex flex-col items-center gap-3 p-5 rounded-2xl border-2 transition-all cursor-pointer text-center
                  ${measurementType === 'Maap'
                    ? 'border-color-accent-purple bg-color-accent-purple/10 shadow-lg shadow-color-accent-purple/10'
                    : 'border-border-subtle bg-bg-secondary hover:border-border-medium'}`}>
                <div className={`w-12 h-12 rounded-xl flex items-center justify-center text-2xl transition-all
                  ${measurementType === 'Maap' ? 'bg-color-accent-purple/20 text-color-accent-purple' : 'bg-bg-hover text-text-muted'}`}>
                  🧵
                </div>
                <div>
                  <p className={`text-sm font-extrabold ${measurementType === 'Maap' ? 'text-color-accent-purple' : 'text-text-main'}`}>Maap</p>
                  <p className="text-[10px] text-text-muted mt-0.5 leading-relaxed">Customer gives cloth directly. Tailor takes photo as reference.</p>
                </div>
                {measurementType === 'Maap' && (
                  <span className="text-[9px] font-black uppercase tracking-wider px-2 py-0.5 bg-color-accent-purple text-white-forced rounded-full">Selected</span>
                )}
              </button>

              {/* Measurements card */}
              <button type="button" onClick={() => { setMeasurementType('Measurements'); setMaapPhoto(null); setMaapPhotoError(''); }}
                className={`flex flex-col items-center gap-3 p-5 rounded-2xl border-2 transition-all cursor-pointer text-center
                  ${measurementType === 'Measurements'
                    ? 'border-color-accent-blue bg-[#007aff]/10 shadow-lg shadow-[#007aff]/10'
                    : 'border-border-subtle bg-bg-secondary hover:border-border-medium'}`}>
                <div className={`w-12 h-12 rounded-xl flex items-center justify-center transition-all
                  ${measurementType === 'Measurements' ? 'bg-[#007aff]/20 text-[#007aff]' : 'bg-bg-hover text-text-muted'}`}>
                  <MdStraighten className="w-6 h-6" />
                </div>
                <div>
                  <p className={`text-sm font-extrabold ${measurementType === 'Measurements' ? 'text-[#007aff]' : 'text-text-main'}`}>Measurements</p>
                  <p className="text-[10px] text-text-muted mt-0.5 leading-relaxed">Fill in standard body measurements for this garment.</p>
                </div>
                {measurementType === 'Measurements' && (
                  <span className="text-[9px] font-black uppercase tracking-wider px-2 py-0.5 bg-[#007aff] text-white-forced rounded-full">Selected</span>
                )}
              </button>
            </div>

            {/* ── Maap: Photo Capture ── */}
            {measurementType === 'Maap' && (
              <div className="flex flex-col gap-4">
                <div className="flex items-center gap-2">
                  <MdCamera className="w-4 h-4 text-color-accent-purple" />
                  <p className="text-sm font-bold text-text-main">Maap Photo <span className="text-color-accent-pink">*</span></p>
                  <span className="text-[10px] text-text-muted font-semibold">{tf('maapPhotoRequired', 'Required — take photo of the cloth given by customer')}</span>
                </div>

                {maapPhoto ? (
                  <div className="relative rounded-2xl overflow-hidden border-2 border-color-accent-purple/40 shadow-lg">
                    <img src={maapPhoto.preview} alt="Maap" className="w-full max-h-64 object-cover" />
                    <div className="absolute inset-0 bg-gradient-to-t from-black/60 via-transparent to-transparent" />
                    <div className="absolute bottom-3 left-4 right-4 flex items-center justify-between">
                      <div className="flex items-center gap-1.5 text-xs text-white font-bold">
                        <MdCheckCircle className="w-4 h-4 text-emerald-400" />
                        Photo captured
                      </div>
                      <button type="button" onClick={() => setMaapPhoto(null)}
                        className="p-1 bg-white/20 hover:bg-white/30 rounded-lg text-white transition-all cursor-pointer">
                        <MdClose className="w-4 h-4" />
                      </button>
                    </div>
                  </div>
                ) : (
                  <div className={`flex flex-col items-center justify-center gap-4 p-8 rounded-2xl border-2 border-dashed transition-all
                    ${maapPhotoError ? 'border-color-accent-pink bg-color-accent-pink/5' : 'border-border-medium bg-bg-secondary hover:border-color-accent-purple/40'}`}>
                    <div className="w-16 h-16 rounded-2xl bg-bg-hover flex items-center justify-center">
                      <MdCamera className="w-8 h-8 text-text-muted" />
                    </div>
                    <div className="text-center">
                      <p className="text-sm font-bold text-text-main">{tf('noPhotoYet', 'No photo yet')}</p>
                      <p className="text-[11px] text-text-muted mt-0.5">{tf('takePhotoOrUpload', 'Take a photo with your camera or upload from gallery')}</p>
                    </div>
                    <div className="flex gap-3">
                      {/* Camera capture (mobile) */}
                      <input ref={cameraInputRef} type="file" accept="image/*" capture="environment" className="hidden" onChange={handlePhotoCapture} />
                      <button type="button" onClick={() => cameraInputRef.current?.click()}
                        className="flex items-center gap-2 px-4 py-2.5 bg-color-accent-purple text-white-forced rounded-xl text-xs font-bold shadow-lg shadow-color-accent-purple/20 hover:bg-color-accent-purple/90 transition-all cursor-pointer">
                        <MdCamera className="w-4 h-4 text-white-forced" />
                        {tf('takePhoto', 'Take Photo')}
                      </button>
                      {/* Gallery upload */}
                      <input ref={fileInputRef} type="file" accept="image/*" className="hidden" onChange={handlePhotoCapture} />
                      <button type="button" onClick={() => fileInputRef.current?.click()}
                        className="flex items-center gap-2 px-4 py-2.5 bg-bg-hover border border-border-medium text-text-main rounded-xl text-xs font-bold hover:bg-bg-card-hover transition-all cursor-pointer">
                        <MdPhotoLibrary className="w-4 h-4" />
                        {tf('upload', 'Upload')}
                      </button>
                    </div>
                  </div>
                )}

                {maapPhotoError && (
                  <p className="text-xs text-color-accent-pink font-bold flex items-center gap-1">
                    ⚠ {maapPhotoError}
                  </p>
                )}
              </div>
            )}

            {/* ── Measurements Form ── */}
            {measurementType === 'Measurements' && (() => {
              const getDefaultFieldsForType = (typeName) => {
                const tLower = String(typeName || '').toLowerCase();
                if (tLower === 'blouse') {
                  return ['chest', 'waist', 'hips', 'shoulder', 'sleeves', 'frontNeck', 'backNeck', 'length'];
                }
                if (tLower === 'lehenga') {
                  return ['chest', 'waist', 'hips', 'shoulder', 'sleeves', 'lehengaLength', 'choliLength', 'length'];
                }
                if (tLower === 'pants' || tLower === 'pant') {
                  return ['waist', 'hips', 'inseam', 'thigh', 'rise', 'bottom', 'length'];
                }
                if (tLower === 'suit') {
                  return ['chest', 'waist', 'hips', 'shoulder', 'sleeves', 'neck', 'inseam', 'length'];
                }
                return ['chest', 'waist', 'hips', 'shoulder', 'sleeves', 'neck', 'length'];
              };

              const selectedTypes = [];
              const seenTypeKeys = new Set();
              items.forEach((it) => {
                const name = String(it.apparelType || '').trim();
                const key = name.toLowerCase();
                if (name && !seenTypeKeys.has(key)) {
                  seenTypeKeys.add(key);
                  selectedTypes.push(name);
                }
              });
              if (selectedTypes.length === 0 && apparelType) {
                selectedTypes.push(apparelType);
              }

              const combinedFields = [];
              const seenFields = new Set();
              selectedTypes.forEach((typeName) => {
                const match = (catalogItems || []).find(
                  (c) => String(c.name || '').toLowerCase() === String(typeName).toLowerCase(),
                );
                const list = Array.isArray(match?.measurement_fields) && match.measurement_fields.length > 0
                  ? match.measurement_fields
                  : getDefaultFieldsForType(typeName);
                list.forEach((f) => {
                  const clean = String(f || '').trim();
                  if (clean && !seenFields.has(clean)) {
                    seenFields.add(clean);
                    combinedFields.push(clean);
                  }
                });
              });

              const labelText = selectedTypes.length > 1
                ? selectedTypes.map((n) => tf('apparel' + n, n)).join(' + ')
                : (selectedTypes[0] || apparelType);

              return (
                <MeasurementForm
                  apparelType={labelText}
                  fields={combinedFields}
                  measurements={measurements}
                  onChange={setMeasurements}
                />
              );
            })()}

            {/* Submit row */}
            <div className="flex flex-col gap-3 border-t border-border-subtle pt-4">
              {submitError && (
                <p className="text-xs text-color-accent-pink font-bold text-center animate-pulse">{submitError}</p>
              )}
              <div className="flex justify-end gap-3">
                <Button variant="dark" onClick={() => navigate('/orders')} className="cursor-pointer">
                  {tf('cancel', 'Cancel')}
                </Button>
                <Button variant="primary" type="submit" disabled={submitLoading} className="cursor-pointer">
                  <GiSewingNeedle className="w-5 h-5 animate-spin" style={{ animationDuration: '3s' }} />
                  <span>{submitLoading ? tf('saving', 'Saving...') : tf('createOrderLockLedger', 'Create Order & Lock to Ledger')}</span>
                </Button>
              </div>
            </div>
          </Card>
        </div>
      </div>
    </form>
  );
};

export default NewOrder;
