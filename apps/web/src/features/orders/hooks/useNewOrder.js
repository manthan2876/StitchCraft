import { useState, useEffect } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { api } from '../../../services/api';
import { uploadToPrivateBucket } from '../../../services/storage';
import { normalizeCustomer, rupeesToPaise, unwrapData } from '../../../services/v1Adapters';
import {
  validateMinLength,
  validatePhone,
  validateNumber,
  validateDate,
} from '../../../utils/formValidators';

export const useNewOrder = (_tf) => {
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
  const [apparelType, setApparelType] = useState('Suit');
  const [items, setItems] = useState([
    { id: '1', apparelType: 'Suit', quantity: 1, price: '', fabric: '' }
  ]);
  const [deliveryDate, setDeliveryDate] = useState('');
  const [totalAmount, setTotalAmount] = useState('');
  const [advancePaid, setAdvancePaid] = useState('');

  const [measurements, setMeasurements] = useState({
    chest: '', waist: '', hips: '', shoulder: '', sleeves: '', neck: '', length: '', notes: ''
  });

  const [submitLoading, setSubmitLoading] = useState(false);
  const [submitError, setSubmitError] = useState('');
  const [fieldErrors, setFieldErrors] = useState({});

  useEffect(() => {
    api.get('/customers')
      .then((res) => setRawCustomers((unwrapData(res)?.customers || []).map(normalizeCustomer)))
      .catch(console.error);
    api.get('/garment-catalog')
      .then((res) => setCatalogItems(unwrapData(res)?.items || []))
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
      api.get(`/customers/${selectedCustomerId}`)
        .then(res => {
          const cust = unwrapData(res)?.customer;
          if (cust?.notes) {
            setMeasurements(prev => ({
              ...prev,
              notes: cust.notes || prev.notes || '',
            }));
          }
        })
        .catch(err => console.warn('Could not preload customer:', err));
    }
  }, [selectedCustomerId, custMode]);

  const handleApparelTypeChange = (e) => {
    const val = e.target.value;
    setApparelType(val);
    if (items.length > 0) {
      setItems((prev) => prev.map((it, idx) => idx === 0 ? { ...it, apparelType: val } : it));
    }
    setMeasurements({
      chest: '', waist: '', hips: '', shoulder: '', sleeves: '', neck: '', length: '', notes: '',
      frontNeck: '', backNeck: '', lehengaLength: '', choliLength: '', inseam: ''
    });
  };

  const addItem = () => {
    setItems((prev) => [
      ...prev,
      { id: String(Date.now()), apparelType: 'Shirt', quantity: 1, price: '', fabric: '' }
    ]);
  };

  const removeItem = (id) => {
    if (items.length <= 1) return;
    const nextItems = items.filter((it) => it.id !== id);
    setItems(nextItems);
    const sum = nextItems.reduce((acc, it) => acc + (parseFloat(it.price) || 0) * (parseInt(it.quantity) || 1), 0);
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
      return { ...it, [field]: value };
    });
    setItems(nextItems);

    if (field === 'price' || field === 'quantity' || field === 'apparelType') {
      const sum = nextItems.reduce((acc, it) => acc + (parseFloat(it.price) || 0) * (parseInt(it.quantity) || 1), 0);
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
        errs.selectedCustomerId = 'Please select a customer';
      }
    }

    const dateErr = validateDate(deliveryDate, 'Delivery date');
    if (dateErr) errs.deliveryDate = dateErr;

    const priceErr = validateNumber(totalAmount, 'Total order value', { allowZero: false });
    if (priceErr) errs.totalAmount = priceErr;

    if (advancePaid !== '' && advancePaid !== undefined) {
      const advErr = validateNumber(advancePaid, 'Advance payment', {
        allowZero: true,
        max: parseFloat(totalAmount) || undefined,
      });
      if (advErr) errs.advancePaid = advErr;
    }

    if (needsAster) {
      const spErr = validateNumber(asterSellingPrice, 'Lining charge', { allowZero: true });
      if (spErr) errs.asterSellingPrice = spErr;
    }

    // Validate: Maap requires photo
    if (measurementType === 'Maap' && !maapPhoto) {
      errs.maapPhoto = 'Please take or upload a photo of the cloth (maap) before submitting.';
      setMaapPhotoError('Please take or upload a photo of the cloth (maap) before submitting.');
    }

    if (Object.keys(errs).length > 0) {
      setFieldErrors(errs);
      setSubmitError('Please fix the indicated errors before submitting.');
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

      const shirtFields = ['neck', 'chest', 'waist', 'hips', 'shoulder', 'sleeves', 'length', 'frontNeck', 'backNeck', 'notes'];
      const pantFields = ['length', 'waist', 'hips', 'inseam', 'thigh', 'rise', 'bottom', 'notes'];
      const shirt = {};
      const pant = {};
      shirtFields.forEach(f => { if (measurements[f] !== undefined && measurements[f] !== '') shirt[f] = measurements[f]; });
      pantFields.forEach(f => { if (measurements[f] !== undefined && measurements[f] !== '') pant[f] = measurements[f]; });

      const effectiveApparelType = items.length > 1
        ? items.map(it => `${it.apparelType}${it.quantity > 1 ? ` x${it.quantity}` : ''}`).join(', ')
        : (items[0]?.apparelType || apparelType);

      let resolvedCustomerId = customerId;
      if (custMode === 'new' && !resolvedCustomerId) {
        const custRes = await api.post('/customers', {
          name: customerName,
          phone: newCustPhone,
        });
        resolvedCustomerId = unwrapData(custRes)?.customer?.id;
      }

      const defaultDueDate = deliveryDate || new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString().split('T')[0];
      const liningRupees = needsAster ? (parseFloat(asterSellingPrice) || 0) : 0;
      const orderData = {
        idempotencyKey: crypto.randomUUID(),
        customerId: custMode === 'select' ? customerId : undefined,
        newCustomer: custMode === 'new' ? { name: customerName, phone: newCustPhone || null } : undefined,
        advancePaise: rupeesToPaise(parseFloat(advancePaid) || 0),
        method: 'cash',
        notes: measurements.notes || null,
        garments: items.map((it, idx) => ({
          type: String(it.apparelType || apparelType || 'blouse').toLowerCase(),
          dueDate: defaultDueDate,
          status: 'pending',
          urgent: false,
          pricePaise: rupeesToPaise(parseFloat(it.price) || (items.length === 1 ? parseFloat(totalAmount) || 0 : 0)),
          liningPaise: idx === 0 ? rupeesToPaise(liningRupees) : 0,
          hasSample: measurementType === 'Maap',
        })),
      };

      const createdRes = await api.post('/orders', orderData);
      const createdPayload = unwrapData(createdRes);
      const createdOrder = createdPayload?.order;
      const primaryGarmentId = createdPayload?.garments?.[0]?.id;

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
