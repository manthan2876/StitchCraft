import { useState, useEffect } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { api } from '../../../services/api';
import { uploadToPrivateBucket } from '../../../services/storage';
import { normalizeCustomer, rupeesToPaise, unwrapData } from '../../../services/v1Adapters';
import { useLocalizedValidators } from '../../../hooks/useLocalizedValidators';

export const useNewOrder = (tf) => {
  const {
    validateMinLength,
    validatePhone,
    validateNumber,
    validateDate,
    formatApiError,
  } = useLocalizedValidators();
  const navigate = useNavigate();
  const [searchParams] = useSearchParams();
  const queryCustomerId = searchParams.get('customerId');

  const [rawCustomers, setRawCustomers] = useState([]);
  const [catalogItems, setCatalogItems] = useState([]);
  const [inventoryItems, setInventoryItems] = useState([]);

  // Aster state
  const [needsAster, setNeedsAster] = useState(false);
  const [asterQuantity, setAsterQuantity] = useState('');
  const [asterInventoryItem, setAsterInventoryItem] = useState('');
  const [asterSellingPrice, setAsterSellingPrice] = useState('');

  // Measurement type — default Maap
  const [measurementType, setMeasurementType] = useState('Maap');
  const [maapPhoto, setMaapPhoto] = useState(null); // { preview: string, base64: string }
  const [maapPhotoError, setMaapPhotoError] = useState('');

  const [custMode, setCustMode] = useState('select');
  const [selectedCustomerId, setSelectedCustomerId] = useState('');
  const [newCustName, setNewCustName] = useState('');
  const [newCustPhone, setNewCustPhone] = useState('');
  const [apparelType, setApparelType] = useState('');
  const [items, setItems] = useState([
    { id: '1', apparelType: '', quantity: 1, price: '', fabric: '', needsAster: false, asterSellingPrice: '' }
  ]);
  const [deliveryDate, setDeliveryDate] = useState('');
  const [totalAmount, setTotalAmount] = useState('');
  const [advancePaid, setAdvancePaid] = useState('');

  const [measurements, setMeasurements] = useState({
    chest: '', waist: '', hips: '', shoulder: '', sleeves: '', neck: '', length: '', notes: ''
  });
  const [customerMeasurementRecord, setCustomerMeasurementRecord] = useState(null);

  const [submitLoading, setSubmitLoading] = useState(false);
  const [submitError, setSubmitError] = useState('');
  const [fieldErrors, setFieldErrors] = useState({});

  useEffect(() => {
    api.get('/customers')
      .then((res) => setRawCustomers((unwrapData(res)?.customers || []).map(normalizeCustomer)))
      .catch(console.error);
    api.get('/garment-catalog')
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
                ? { ...it, apparelType: first.name, price: it.price || firstPrice }
                : it,
            ),
          );
          if (firstPrice) {
            setTotalAmount((prev) => prev || firstPrice);
          }
        }
      })
      .catch(() => setCatalogItems([]));
    setInventoryItems([]);
  }, []);

  useEffect(() => {
    if (rawCustomers.length > 0) {
      if (queryCustomerId) {
        const match = rawCustomers.find(c => c._id === queryCustomerId || c.id === queryCustomerId);
        if (match) {
          setCustMode('select');
          setSelectedCustomerId(match._id);
          return;
        }
      }
      if (!selectedCustomerId) {
        setSelectedCustomerId(rawCustomers[0]._id);
      }
    }
  }, [queryCustomerId, rawCustomers, selectedCustomerId]);

  useEffect(() => {
    if (selectedCustomerId && custMode === 'select') {
      Promise.all([
        api.get(`/customers/${selectedCustomerId}`).catch(() => null),
        api.get(`/customers/${selectedCustomerId}/measurements`).catch(() => null),
      ])
        .then(([custRes, measRes]) => {
          const cust = custRes ? unwrapData(custRes)?.customer : null;
          const noteText = String(cust?.notes || '').trim();
          const addrText = String(cust?.address || '').trim();

          const records = measRes ? (unwrapData(measRes)?.measurements || []) : [];
          const profileRec = records.find((r) => String(r.garment_type || '').toLowerCase() === 'profile') || null;
          setCustomerMeasurementRecord(profileRec);

          // Merge all existing saved measurements for this customer (oldest first so latest wins)
          const mergedValues = {};
          [...records].reverse().forEach((r) => {
            if (r?.values && typeof r.values === 'object' && !Array.isArray(r.values)) {
              Object.entries(r.values).forEach(([k, v]) => {
                if (v !== undefined && v !== null && String(v).trim() !== '') {
                  mergedValues[k] = v;
                }
              });
            }
          });

          setMeasurements((prev) => ({
            ...prev,
            ...mergedValues,
            notes: mergedValues.notes || (noteText && noteText !== addrText ? noteText : prev.notes || ''),
          }));
        })
        .catch(err => console.warn('Could not preload customer:', err));
    } else if (custMode === 'new') {
      setCustomerMeasurementRecord(null);
    }
  }, [selectedCustomerId, custMode]);

  const handleApparelTypeChange = (e) => {
    const val = e.target.value;
    setApparelType(val);
    if (items.length > 0) {
      setItems((prev) => prev.map((it, idx) => idx === 0 ? { ...it, apparelType: val } : it));
    }
  };

  const calcItemsTotal = (list) =>
    list.reduce((acc, it) => {
      const base = (parseFloat(it.price) || 0) * (parseInt(it.quantity) || 1);
      const lining = it.needsAster ? (parseFloat(it.asterSellingPrice) || 0) : 0;
      return acc + base + lining;
    }, 0);

  const addItem = () => {
    const first = catalogItems[0];
    const firstName = first?.name || '';
    const firstPrice =
      first?.default_price_paise != null && Number(first.default_price_paise) > 0
        ? String(Number(first.default_price_paise) / 100)
        : '';
    setItems((prev) => {
      const next = [
        ...prev,
        { id: String(Date.now()), apparelType: firstName, quantity: 1, price: firstPrice, fabric: '', needsAster: false, asterSellingPrice: '' }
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
            price: String((Number(match.default_price_paise || 0)) / 100),
          };
        }
      }
      if (field === 'needsAster' && !value) {
        return { ...it, needsAster: false, asterSellingPrice: '' };
      }
      return { ...it, [field]: value };
    });
    setItems(nextItems);

    if (field === 'price' || field === 'quantity' || field === 'apparelType' || field === 'needsAster' || field === 'asterSellingPrice') {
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
    } else {
      if (!selectedCustomerId) {
        errs.selectedCustomerId = tf('valRequired', '{field} is required.').replace('{field}', tf('fieldCustomer', 'Customer'));
      }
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

    items.forEach((it, idx) => {
      if (it.needsAster) {
        const spErr = validateNumber(it.asterSellingPrice, tf('liningCharge', 'Lining charge'), { allowZero: true });
        if (spErr) errs[`items.${idx}.asterSellingPrice`] = spErr;
      }
    });

    // Validate: Maap requires photo
    if (measurementType === 'Maap' && !maapPhoto) {
      const msg = tf('maapPhotoRequired', 'Please take or upload a photo of the cloth (maap) before submitting.');
      errs.maapPhoto = msg;
      setMaapPhotoError(msg);
    }

    if (Object.keys(errs).length > 0) {
      setFieldErrors(errs);
      setSubmitError(tf('valPleaseFixErrors', 'Please fix the highlighted fields.'));
      return;
    }

    setSubmitLoading(true);

    let customerName;
    let customerId = undefined;
    if (custMode === 'select') {
      const selected = rawCustomers.find(c => c._id === selectedCustomerId);
      customerName = selected ? selected.name : 'Unknown Client';
      customerId = selected ? selected._id : undefined;
    } else {
      customerName = newCustName || 'New Client';
    }

    try {
      let storagePath = '';
      if (measurementType === 'Maap' && maapPhoto) {
        const response = await fetch(maapPhoto.base64);
        const blob = await response.blob();
        const file = new File([blob], 'maap-photo.jpg', { type: 'image/jpeg' });
        storagePath = await uploadToPrivateBucket('maap-images', file);
      }

      const measurementValues = {};
      Object.entries(measurements || {}).forEach(([key, val]) => {
        if (val !== undefined && val !== null && String(val).trim() !== '') {
          measurementValues[key] = key === 'notes' ? String(val).trim() : val;
        }
      });
      const distinctGarmentTypes = [...new Set(
        items
          .map((it) => String(it.apparelType || '').trim().toLowerCase())
          .filter(Boolean),
      )];
      if (distinctGarmentTypes.length === 0) {
        distinctGarmentTypes.push(String(apparelType || 'blouse').toLowerCase());
      }
      const hasMeasurementValues = measurementType === 'Measurements' && Object.keys(measurementValues).length > 0;
      const measurementsSnapshot = hasMeasurementValues
        ? {
            garmentType: distinctGarmentTypes.join(', '),
            garmentTypes: distinctGarmentTypes,
            values: measurementValues,
          }
        : null;

      // Rely on create_order_atomic via newCustomer when custMode === 'new' to avoid duplicate customers.
      const defaultDueDate = deliveryDate || new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString().split('T')[0];
      const expandedGarments = items.flatMap((it) => {
        const qty = Math.max(1, parseInt(it.quantity, 10) || 1);
        const unitPricePaise = rupeesToPaise(
          parseFloat(it.price) || (items.length === 1 && qty === 1 ? parseFloat(totalAmount) || 0 : 0),
        );
        const liningPaise = it.needsAster ? rupeesToPaise(parseFloat(it.asterSellingPrice) || 0) : 0;
        const garmentBase = {
          type: String(it.apparelType || apparelType || 'blouse').toLowerCase(),
          dueDate: defaultDueDate,
          status: 'pending',
          urgent: false,
          pricePaise: unitPricePaise,
          liningPaise,
          hasSample: measurementType === 'Maap',
          notes: String(it.fabric || '').trim() || null,
        };
        return Array.from({ length: qty }, () => ({ ...garmentBase }));
      });

      const orderData = {
        idempotencyKey: crypto.randomUUID(),
        customerId: custMode === 'select' ? customerId : undefined,
        newCustomer: custMode === 'new' ? { name: customerName, phone: newCustPhone || null } : undefined,
        advancePaise: rupeesToPaise(parseFloat(advancePaid) || 0),
        method: 'cash',
        notes: String(measurements.notes || '').trim() || null,
        measurementsSnapshot,
        garments: expandedGarments,
      };

      const createdRes = await api.post('/orders', orderData);
      const createdPayload = unwrapData(createdRes);
      const createdOrder = createdPayload?.order;
      const primaryGarmentId = createdPayload?.garments?.[0]?.id;

      // Upsert the customer's single combined measurement profile
      const targetCustomerId = createdOrder?.customer_id || customerId;
      if (hasMeasurementValues && targetCustomerId) {
        try {
          if (customerMeasurementRecord?.id && Number.isInteger(customerMeasurementRecord?.version)) {
            const merged = {
              ...(customerMeasurementRecord.values || {}),
              ...measurementValues,
            };
            await api.patch(`/measurements/${customerMeasurementRecord.id}`, {
              garmentType: 'profile',
              values: merged,
              takenOn: new Date().toISOString().slice(0, 10),
              version: customerMeasurementRecord.version,
            });
          } else {
            await api.post(`/customers/${targetCustomerId}/measurements`, {
              garmentType: 'profile',
              values: measurementValues,
              takenOn: new Date().toISOString().slice(0, 10),
            });
          }
        } catch (measErr) {
          console.warn('Order created, but saving customer measurements failed:', measErr);
        }
      }

      // Attach uploaded maap photo to the first garment; keep the order even if attach fails
      if (storagePath && primaryGarmentId) {
        try {
          await api.post(`/garments/${primaryGarmentId}/photos`, {
            path: storagePath,
            kind: 'sample',
          });
        } catch (photoErr) {
          console.warn('Order created, but attaching sample photo failed:', photoErr);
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
    setFieldErrors,
    handleApparelTypeChange,
    handlePhotoCapture,
    handleSubmit,
    calculatedDue,
  };
};
