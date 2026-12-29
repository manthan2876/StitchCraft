import { useEffect, useState } from 'react';
import { MdAdd, MdEdit, MdDelete, MdCheckroom, MdClose, MdUpload } from 'react-icons/md';
import Card from '../components/common/Card';
import Modal from '../components/common/Modal';
import { api } from '../services/api';
import { uploadToPrivateBucket } from '../services/storage';
import { paiseToRupees, rupeesToPaise, unwrapData } from '../services/v1Adapters';
import { formatCurrency } from '../utils/formatters';
import { useLanguage } from '../context/LanguageContext';
import { useLocalizedValidators } from '../hooks/useLocalizedValidators';

const SUGGESTED_FIELDS = [
  'chest', 'waist', 'hips', 'shoulder', 'sleeves', 'neck',
  'length', 'frontNeck', 'backNeck', 'inseam', 'thigh', 'rise', 'bottom',
];

export const GarmentCatalog = () => {
  const { t } = useLanguage();
  const { validateRequired, validateNumber, formatApiError } = useLocalizedValidators();
  const [items, setItems] = useState([]);
  const [loading, setLoading] = useState(true);
  const [modalOpen, setModalOpen] = useState(false);
  const [editing, setEditing] = useState(null);
  const [name, setName] = useState('');
  const [price, setPrice] = useState('');
  const [selectedFields, setSelectedFields] = useState([]);
  const [customField, setCustomField] = useState('');
  const [samplePath, setSamplePath] = useState('');
  const [uploading, setUploading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  const tf = (key, fallback) => {
    const val = t(key);
    return val === key ? fallback : val;
  };

  const fetchItems = async () => {
    setLoading(true);
    try {
      const res = await api.get('/garment-catalog');
      setItems(unwrapData(res)?.items || []);
    } catch (err) {
      console.error('Failed to load garment catalog:', err);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchItems();
  }, []);

  const openCreate = () => {
    setEditing(null);
    setName('');
    setPrice('');
    setSelectedFields(['chest', 'waist', 'length']);
    setCustomField('');
    setSamplePath('');
    setError('');
    setModalOpen(true);
  };

  const openEdit = (item) => {
    setEditing(item);
    setName(item.name || '');
    setPrice(String(paiseToRupees(item.default_price_paise)));
    setSelectedFields(Array.isArray(item.measurement_fields) ? item.measurement_fields : []);
    setCustomField('');
    setSamplePath(item.sample_image_path || '');
    setError('');
    setModalOpen(true);
  };

  const toggleField = (field) => {
    setSelectedFields((prev) =>
      prev.includes(field) ? prev.filter((f) => f !== field) : [...prev, field]
    );
  };

  const addCustomField = () => {
    const trimmed = customField.trim();
    if (!trimmed) return;
    if (!selectedFields.includes(trimmed)) {
      setSelectedFields((prev) => [...prev, trimmed]);
    }
    setCustomField('');
  };

  const handleSampleUpload = async (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setUploading(true);
    setError('');
    try {
      const path = await uploadToPrivateBucket('maap-images', file);
      setSamplePath(path);
    } catch (err) {
      setError(err.message || 'Failed to upload sample image.');
    } finally {
      setUploading(false);
    }
  };

  const handleSave = async (e) => {
    e.preventDefault();
    const nameErr = validateRequired(name, tf('fieldGarmentName', 'Garment name'));
    if (nameErr) {
      setError(nameErr);
      return;
    }
    if (price !== '') {
      const priceErr = validateNumber(price, tf('fieldPrice', 'Price'), { allowZero: true, min: 0 });
      if (priceErr) {
        setError(priceErr);
        return;
      }
    }
    setSaving(true);
    setError('');
    try {
      const payload = {
        name: name.trim(),
        defaultPricePaise: rupeesToPaise(parseFloat(price) || 0),
        measurementFields: selectedFields,
        sampleImagePath: samplePath || null,
      };
      if (editing) {
        await api.patch(`/garment-catalog/${editing.id}`, { ...payload, version: editing.version });
      } else {
        await api.post('/garment-catalog', payload);
      }
      setModalOpen(false);
      await fetchItems();
    } catch (err) {
      setError(formatApiError(err));
    } finally {
      setSaving(false);
    }
  };

  const handleDelete = async (item) => {
    try {
      await api.delete(`/garment-catalog/${item.id}`, { version: item.version });
      await fetchItems();
    } catch (err) {
      alert(err.message || 'Failed to delete garment.');
    }
  };

  return (
    <div className="flex flex-col gap-6 text-left">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <h2 className="text-xl font-bold text-text-main tracking-wide">
            {tf('garmentCatalog', 'Garment Catalog')}
          </h2>
          <p className="text-xs text-text-muted mt-0.5 font-medium">
            {tf('garmentCatalogSub', 'Configure garment prices, required measurements, and sample photos')}
          </p>
        </div>
        <button
          type="button"
          onClick={openCreate}
          className="btn-tactile flex items-center gap-2 self-start sm:self-auto cursor-pointer"
        >
          <MdAdd className="w-5 h-5 text-white-forced" />
          <span className="text-white-forced">{tf('addGarment', 'Add Garment')}</span>
        </button>
      </div>

      {loading ? (
        <div className="py-12 text-center text-sm text-text-muted">{tf('loadingCatalog', 'Loading catalog...')}</div>
      ) : items.length === 0 ? (
        <Card className="py-14 text-center flex flex-col items-center gap-3">
          <MdCheckroom className="w-10 h-10 text-text-muted opacity-50" />
          <p className="text-sm font-bold text-text-main">{tf('noCatalogItems', 'No garment types configured yet')}</p>
          <p className="text-xs text-text-muted">{tf('noCatalogItemsDesc', 'Add your stitching prices and required measurements to speed up order entry.')}</p>
        </Card>
      ) : (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
          {items.map((item) => (
            <Card key={item.id} className="flex flex-row items-stretch gap-4">
              {item.sample_image_url ? (
                <img
                  src={item.sample_image_url}
                  alt={item.name}
                  className="w-28 h-28 rounded-xl object-cover border border-border-subtle shrink-0 bg-bg-primary self-center"
                />
              ) : (
                <div className="w-28 h-28 rounded-xl border border-border-subtle bg-bg-primary flex items-center justify-center text-text-muted shrink-0 self-center">
                  <MdCheckroom className="w-10 h-10 opacity-60" />
                </div>
              )}

              <div className="flex-1 min-w-0 flex flex-col justify-between gap-3">
                <div className="flex items-start justify-between gap-2">
                  <div className="min-w-0">
                    <h3 className="text-base font-bold text-text-main truncate">{item.name}</h3>
                    <p className="text-sm font-bold text-color-accent-emerald mt-0.5">
                      {formatCurrency(paiseToRupees(item.default_price_paise))}
                    </p>
                  </div>
                  <div className="flex items-center gap-1 shrink-0">
                    <button
                      type="button"
                      onClick={() => openEdit(item)}
                      className="p-2 rounded-lg border border-border-subtle hover:bg-bg-hover text-color-accent-purple cursor-pointer"
                      title={tf('edit', 'Edit')}
                    >
                      <MdEdit className="w-4 h-4" />
                    </button>
                    <button
                      type="button"
                      onClick={() => handleDelete(item)}
                      className="p-2 rounded-lg border border-border-subtle hover:bg-bg-hover text-color-accent-pink cursor-pointer"
                      title={tf('delete', 'Delete')}
                    >
                      <MdDelete className="w-4 h-4" />
                    </button>
                  </div>
                </div>

                <div className="flex flex-wrap gap-1.5">
                  {(item.measurement_fields || []).map((f) => (
                    <span key={f} className="px-2 py-0.5 text-[11px] font-semibold rounded-md bg-bg-primary border border-border-subtle text-text-muted">
                      {tf(f, f)}
                    </span>
                  ))}
                  {(item.measurement_fields || []).length === 0 && (
                    <span className="text-xs text-text-muted">{tf('notSpecified', 'Not specified')}</span>
                  )}
                </div>
              </div>
            </Card>
          ))}
        </div>
      )}

      <Modal
        isOpen={modalOpen}
        onClose={() => { if (!saving) setModalOpen(false); }}
        title={editing ? tf('editGarmentType', 'Edit Garment Type') : tf('addGarment', 'Add Garment')}
      >
        <form onSubmit={handleSave} noValidate className="flex flex-col gap-4">
          <div className="flex flex-col gap-1">
            <label className="text-xs font-semibold text-text-muted">{tf('garment', 'Garment')} *</label>
            <input
              type="text"
              required
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="e.g. Blouse, Kurta, Suit"
              className="w-full px-3.5 py-2.5 bg-bg-input border border-border-subtle rounded-lg text-sm text-text-main outline-none focus:border-color-accent-purple"
            />
          </div>

          <div className="flex flex-col gap-1">
            <label className="text-xs font-semibold text-text-muted">{tf('price', '₹ Price')}</label>
            <input
              type="number"
              min="0"
              value={price}
              onChange={(e) => setPrice(e.target.value)}
              placeholder="e.g. 500"
              className="w-full px-3.5 py-2.5 bg-bg-input border border-border-subtle rounded-lg text-sm text-text-main outline-none focus:border-color-accent-purple"
            />
          </div>

          <div className="flex flex-col gap-2">
            <label className="text-xs font-semibold text-text-muted">{tf('requiredMeasurements', 'Required Measurements')}</label>
            <div className="flex flex-wrap gap-1.5">
              {SUGGESTED_FIELDS.map((field) => {
                const active = selectedFields.includes(field);
                return (
                  <button
                    type="button"
                    key={field}
                    onClick={() => toggleField(field)}
                    className={`px-2.5 py-1 rounded-lg text-xs font-semibold border cursor-pointer transition-colors ${
                      active
                        ? 'bg-color-accent-purple text-text-inverse border-color-accent-purple'
                        : 'bg-bg-primary text-text-muted border-border-subtle'
                    }`}
                  >
                    {tf(field, field)}
                  </button>
                );
              })}
            </div>
            <div className="flex gap-2 mt-1">
              <input
                type="text"
                value={customField}
                onChange={(e) => setCustomField(e.target.value)}
                placeholder={tf('customMeasurementField', 'Add custom field')}
                className="flex-1 min-w-0 px-3 py-2 bg-bg-input border border-border-subtle rounded-lg text-xs text-text-main outline-none"
              />
              <button
                type="button"
                onClick={addCustomField}
                className="px-3 py-2 rounded-lg border border-border-medium bg-bg-primary text-xs font-semibold text-text-main cursor-pointer"
              >
                +
              </button>
            </div>
            {selectedFields.length > 0 && (
              <div className="flex flex-wrap gap-1.5 mt-1">
                {selectedFields.map((f) => (
                  <span key={f} className="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-bg-secondary border border-border-subtle text-xs text-text-main">
                    {tf(f, f)}
                    <button type="button" onClick={() => toggleField(f)} className="text-text-muted hover:text-color-accent-pink cursor-pointer">
                      <MdClose className="w-3 h-3" />
                    </button>
                  </span>
                ))}
              </div>
            )}
          </div>

          <div className="flex flex-col gap-1.5">
            <label className="text-xs font-semibold text-text-muted">{tf('sampleImage', 'Sample Image')}</label>
            <label className="flex items-center justify-center gap-2 px-4 py-2.5 rounded-lg border border-border-medium bg-bg-primary text-xs font-semibold text-text-main cursor-pointer">
              <MdUpload className="w-4 h-4 text-color-accent-purple" />
              <span>{uploading ? tf('uploading', 'Uploading...') : (samplePath ? tf('sampleImageSet', 'Sample image attached') : tf('upload', 'Upload'))}</span>
              <input type="file" accept="image/*" onChange={handleSampleUpload} className="hidden" />
            </label>
          </div>

          {error && <p className="text-xs text-color-accent-pink font-semibold">{error}</p>}

          <div className="flex gap-3 mt-2">
            <button type="button" onClick={() => setModalOpen(false)} className="flex-1 py-2.5 rounded-lg border border-border-medium bg-bg-secondary text-text-main font-semibold cursor-pointer">
              {tf('cancel', 'Cancel')}
            </button>
            <button type="submit" disabled={saving || uploading} className="flex-1 py-2.5 rounded-lg bg-color-accent-purple text-text-inverse font-semibold disabled:opacity-50 cursor-pointer">
              {saving ? tf('saving', 'Saving...') : tf('save', 'Save')}
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
};

export default GarmentCatalog;
