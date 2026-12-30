import { useState, useEffect } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { api } from '../../../services/api';
import { uploadToPrivateBucket } from '../../../services/storage';
import { createClientUuid, rupeesToPaise, unwrapData } from '../../../utils/v3Formatters';
import { useLocalizedValidators } from '../../../hooks/useLocalizedValidators';

export const useNewOrder = (tf) => {
  const {
    validateMinLength,
    validatePhone,
    validateNumber,
    validateDate,
  } = useLocalizedValidators();
  const navigate = useNavigate();
  const [searchParams] = useSearchParams();
  const queryCustomerId = searchParams.get('customerId');

  const [rawCustomers, setRawCustomers] = useState([]);
  const [catalogItems, setCatalogItems] = useState([]);

  const [measurementType, setMeasurementType] = useState('Maap');
  const [maapPhoto, setMaapPhoto] = useState(null);
  const [maapPhotoError, setMaapPhotoError] = useState('');

  const [custMode, setCustMode] = useState('select');
  const [selectedCustomerId, setSelectedCustomerId] = useState('');
  const [newCustName, setNewCustName] = useState('');
  const [newCustPhone, setNewCustPhone] = useState('');
  const [apparelType, setApparelType] = useState('');
  const [items, setItems] = useState([
    { id: '1', apparelType: '', garmentTypeId: null, quantity: 1, price: '', fabric: '', needsAster: false, asterSellingPrice: '' },
  ]);
  const [deliveryDate, setDeliveryDate] = useState('');
  const [totalAmount, setTotalAmount] = useState('');
  const [advancePaid, setAdvancePaid] = useState('');
  const [paymentMethod, setPaymentMethod] = useState('cash');

  const [measurements, setMeasurements] = useState({
    chest: '', waist: '', hips: '', shoulder: '', sleeves: '', neck: '', length: '', notes: '',
  });
  const [customerMeasurementRecord, setCustomerMeasurementRecord] = useState(null);

  const [submitLoading, setSubmitLoading] = useState(false);
  const [submitError, setSubmitError] = useState('');
  const [fieldErrors, setFieldErrors] = useState({});

  useEffect(() => {
    api.get('/customers')
      .then((res) => setRawCustomers(unwrapData(res)?.customers || []))
      .catch(console.error);
    api.get('/garment-types')
      .then((res) => {
        const fetched = unwrapData(res)?.items || [];
        setCatalogItems(fetched);
        if (fetched.length > 0) {
          const first = fetched[0];
          const firstPrice =
            first.default_price_paise != null && Number(first.default_price_paise) > 0
              ? String(Number(first.default_price_paise) / 100)
              : '';
          setApparelType((prev) => prev || first.name);
          setItems((prev) =>
            prev.map((it, idx) =>
              idx === 0 && !it.apparelType
                ? { ...it, apparelType: first.name, garmentTypeId: first.id, price: it.price || firstPrice }
                : it,
            ),
          );
          if (firstPrice) setTotalAmount((prev) => prev || firstPrice);
        }
      })
      .catch(() => setCatalogItems([]));
  }, []);

  useEffect(() => {
    if (rawCustomers.length > 0) {
      if (queryCustomerId) {
        const match = rawCustomers.find((c) => c.id === queryCustomerId);
        if (match) {
          setCustMode('select');
          setSelectedCustomerId(match.id);
          return;
        }
      }
      if (!selectedCustomerId) {
        setSelectedCustomerId(rawCustomers[0].id);
      }
    }
  }, [queryCustomerId, rawCustomers, selectedCustomerId]);

  useEffect(() => {
    if (selectedCustomerId && custMode === 'select') {
      api.get(`/customers/${selectedCustomerId}/measurements`)
        .then((res) => {
          const records = unwrapData(res)?.measurements || [];
          const latest = records[0] || null;
          setCustomerMeasurementRecord(latest);

          const merged = {};
          [...records].reverse().forEach((r) => {
            if (r?.data && typeof r.data === 'object' && !Array.isArray(r.data)) {
              Object.entries(r.data).forEach(([k, v]) => {
                if (v !== undefined && v !== null && String(v).trim() !== '') {
                  merged[k] = v;
                }
              });
            }
          });
          setMeasurements((prev) => ({ ...prev, ...merged }));
        })
        .catch(() => setCustomerMeasurementRecord(null));
    } else if (custMode === 'new') {
      setCustomerMeasurementRecord(null);
    }
  }, [selectedCustomerId, custMode]);

  const handleApparelTypeChange = (e) => {
    const val = e.target.value;
    setApparelType(val);
    const match = catalogItems.find((c) => c.name.toLowerCase() === String(val).toLowerCase());
    if (items.length > 0) {
      setItems((prev) =>
        prev.map((it, idx) =>
          idx === 0 ? { ...it, apparelType: val, garmentTypeId: match?.id || null } : it,
        ),
      );
    }
  };

  const calcItemsTotal = (list) =>
    list.reduce((acc, it) => {
      const base = (parseFloat(it.price) || 0) * (parseInt(it.quantity, 10) || 1);
      const lining = it.needsAster ? (parseFloat(it.asterSellingPrice) || 0) : 0;
      return acc + base + lining;
    }, 0);

  const addItem = () => {
    const first = catalogItems[0];
    const firstPrice =
      first?.default_price_paise != null && Number(first.default_price_paise) > 0
        ? String(Number(first.default_price_paise) / 100)
        : '';
    setItems((prev) => {
      const next = [
        ...prev,
        { id: createClientUuid(), apparelType: first?.name || '', garmentTypeId: first?.id || null, quantity: 1, price: firstPrice, fabric: '', needsAster: false, asterSellingPrice: '' },
      ];
      const sum = calcItemsTotal(next);
      if (sum > 0) setTotalAmount(String(sum));
      return next;
    });
  };

  const removeItem = (id) => {
    if (items.length <= 1) return;
    const nextItems = items.filter((it) => it.id !== id);
    setItems(nextItems);
    const sum = calcItemsTotal(nextItems);
    if (sum > 0) setTotalAmount(String(sum));
  };

  const updateItem = (id, field, value) => {
    const nextItems = items.map((it) => {
      if (it.id !== id) return it;
      if (field === 'apparelType') {
        const match = catalogItems.find((c) => c.name.toLowerCase() === String(value).toLowerCase());
        if (match) {
          return {
            ...it,
            apparelType: value,
            garmentTypeId: match.id,
            price: String(Number(match.default_price_paise || 0) / 100),
          };
        }
        return { ...it, apparelType: value, garmentTypeId: null };
      }
      if (field === 'needsAster' && !value) {
        return { ...it, needsAster: false, asterSellingPrice: '' };
      }
      return { ...it, [field]: value };
    });
    setItems(nextItems);

    if (['price', 'quantity', 'apparelType', 'needsAster', 'asterSellingPrice'].includes(field)) {
      const sum = calcItemsTotal(nextItems);
      if (sum > 0) setTotalAmount(String(sum));
    }
    if (field === 'apparelType' && items.length === 1) {
      setApparelType(value);
    }
  };

  const handlePhotoCapture = (e) => {
    const file = e.target.files[0];
    if (!file) return;
    if (file.size > 5 * 1024 * 1024) {
      setMaapPhotoError('Photo must be under 5 MB.');
      return;
    }
    setMaapPhotoError('');
    const reader = new FileReader();
    reader.readAsDataURL(file);
    reader.onloadend = () => {
      setMaapPhoto({ preview: reader.result, base64: reader.result });
    };
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    setSubmitError('');
    setFieldErrors({});
    const errs = {};

    if (custMode === 'new') {
      const nameErr = validateMinLength(newCustName, 2, 'Customer name');
      if (nameErr) errs.newCustName = nameErr;
      if (newCustPhone && newCustPhone.trim()) {
        const phoneErr = validatePhone(newCustPhone, false);
        if (phoneErr) errs.newCustPhone = phoneErr;
      }
    } else if (!selectedCustomerId) {
      errs.selectedCustomerId = tf('valRequired', '{field} is required.').replace('{field}', tf('fieldCustomer', 'Customer'));
    }

    const dateErr = validateDate(deliveryDate, tf('fieldDueDate', 'Delivery date'));
    if (dateErr) errs.deliveryDate = dateErr;

    const priceErr = validateNumber(totalAmount, tf('fieldPrice', 'Total order value'), { allowZero: false });
    if (priceErr) errs.totalAmount = priceErr;

    if (advancePaid !== '' && advancePaid !== undefined) {
      const advErr = validateNumber(advancePaid, tf('advancePaid', 'Advance payment'), {
        allowZero: true,
        max: parseFloat(totalAmount) || undefined,
      });
      if (advErr) errs.advancePaid = advErr;
    }

    if (Object.keys(errs).length > 0) {
      setFieldErrors(errs);
      setSubmitError(tf('valPleaseFixErrors', 'Please fix the highlighted fields.'));
      return;
    }

    setSubmitLoading(true);
    try {
      // 1. Ensure parent customer exists (with stable client UUID for safe retries).
      let targetCustomerId = selectedCustomerId;
      if (custMode === 'new') {
        targetCustomerId = createClientUuid();
        const custRes = await api.post('/customers', {
          id: targetCustomerId,
          name: newCustName.trim(),
          phone: newCustPhone.trim() || null,
        });
        targetCustomerId = unwrapData(custRes)?.customer?.id || targetCustomerId;
      }

      // 2. Upload optional sample photo before creating/updating garment.
      let samplePhotoPath = null;
      if (measurementType === 'Maap' && maapPhoto) {
        const response = await fetch(maapPhoto.base64);
        const blob = await response.blob();
        const file = new File([blob], 'sample-photo.jpg', { type: 'image/jpeg' });
        samplePhotoPath = await uploadToPrivateBucket('maap-images', file);
      }

      // 3. Collect clean measurement key-value object.
      const measurementData = {};
      Object.entries(measurements || {}).forEach(([key, val]) => {
        if (val !== undefined && val !== null && String(val).trim() !== '') {
          measurementData[key] = key === 'notes' ? String(val).trim() : val;
        }
      });
      const hasMeasurementValues = Object.keys(measurementData).length > 0;

      // 4. Create order via atomic create_order RPC with stable client UUIDs.
      const defaultDueDate = deliveryDate || new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString().split('T')[0];
      const expandedGarments = items.flatMap((it) => {
        const qty = Math.max(1, parseInt(it.quantity, 10) || 1);
        const unitPricePaise = rupeesToPaise(
          parseFloat(it.price) || (items.length === 1 && qty === 1 ? parseFloat(totalAmount) || 0 : 0),
        );
        const liningPaise = it.needsAster ? rupeesToPaise(parseFloat(it.asterSellingPrice) || 0) : 0;
        const garmentBase = {
          type_name: String(it.apparelType || apparelType || 'Blouse').trim() || 'Blouse',
          garment_type_id: it.garmentTypeId || null,
          due_date: defaultDueDate,
          price_paise: unitPricePaise,
          lining_paise: liningPaise,
          measurements: hasMeasurementValues ? measurementData : null,
          urgent: false,
          notes: String(it.fabric || '').trim() || null,
        };
        return Array.from({ length: qty }, () => ({ ...garmentBase }));
      });

      const orderId = createClientUuid();
      const advancePaise = rupeesToPaise(parseFloat(advancePaid) || 0);
      const advanceId = advancePaise > 0 ? createClientUuid() : null;

      const createdRes = await api.post('/orders', {
        id: orderId,
        customerId: targetCustomerId,
        advancePaise,
        advanceId,
        method: paymentMethod,
        notes: String(measurements.notes || '').trim() || null,
        garments: expandedGarments,
      });
      const createdPayload = unwrapData(createdRes);
      const createdOrder = createdPayload?.order;
      const primaryGarment = createdPayload?.garments?.[0];

      // 5. Save/key-merge customer measurements so future edits preserve untouched keys.
      if (hasMeasurementValues && targetCustomerId) {
        try {
          if (customerMeasurementRecord?.id) {
            await api.patch(`/measurements/${customerMeasurementRecord.id}`, {
              data: measurementData,
              mutationId: createClientUuid(),
            });
          } else {
            await api.post(`/customers/${targetCustomerId}/measurements`, {
              id: createClientUuid(),
              garmentTypeId: items[0]?.garmentTypeId || null,
              data: measurementData,
            });
          }
        } catch (measErr) {
          console.warn('Order created, but saving measurements failed:', measErr);
        }
      }

      // 6. Save uploaded sample photo directly on garments.sample_photo_path.
      if (samplePhotoPath && primaryGarment?.id) {
        try {
          await api.patch(`/garments/${primaryGarment.id}`, {
            samplePhotoPath,
            version: primaryGarment.version,
          });
        } catch (photoErr) {
          console.warn('Order created, but saving sample photo path failed:', photoErr);
        }
      }

      navigate(createdOrder?.id ? `/orders/${createdOrder.id}` : '/orders');
    } catch (err) {
      setSubmitError(err.message || 'Failed to create order.');
    } finally {
      setSubmitLoading(false);
    }
  };

  const calculatedDue = (parseFloat(totalAmount) || 0) - (parseFloat(advancePaid) || 0);

  return {
    rawCustomers,
    catalogItems,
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
    paymentMethod,
    setPaymentMethod,
    measurements,
    setMeasurements,
    submitLoading,
    submitError,
    fieldErrors,
    setFieldErrors,
    handleApparelTypeChange,
    handlePhotoCapture,
    handleSubmit,
    calculatedDue,
  };
};
