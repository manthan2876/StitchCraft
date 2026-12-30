import { useEffect, useState, useCallback } from 'react';
import { Link } from 'react-router-dom';
import { MdAdd, MdSearch, MdGroups, MdChevronRight } from 'react-icons/md';
import { api } from '../services/api';
import { paiseToRupees, unwrapData } from '../services/v1Adapters';
import { formatCurrency } from '../utils/formatters';
import Modal from '../components/common/Modal';

export const Families = () => {
  const [families, setFamilies] = useState([]);
  const [query, setQuery] = useState('');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [modalOpen, setModalOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [form, setForm] = useState({ familyName: '', phone: '', area: '', address: '' });

  const loadFamilies = useCallback(async (q = '') => {
    setLoading(true);
    setError('');
    try {
      const qs = q.trim() ? `?q=${encodeURIComponent(q.trim())}` : '';
      const res = await api.get(`/households${qs}`);
      const data = unwrapData(res);
      setFamilies(Array.isArray(data?.households) ? data.households : []);
    } catch (err) {
      setError(err?.message || 'Failed to load families');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    const timer = setTimeout(() => loadFamilies(query), 200);
    return () => clearTimeout(timer);
  }, [query, loadFamilies]);

  const handleCreate = async (e) => {
    e.preventDefault();
    if (form.familyName.trim().length < 2) return;
    setSaving(true);
    setError('');
    try {
      await api.post('/households', {
        familyName: form.familyName.trim(),
        phone: form.phone.trim() || undefined,
        area: form.area.trim() || undefined,
        address: form.address.trim() || undefined,
      });
      setForm({ familyName: '', phone: '', area: '', address: '' });
      setModalOpen(false);
      await loadFamilies(query);
    } catch (err) {
      setError(err?.message || 'Could not create family');
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="p-4 md:p-6 max-w-5xl mx-auto space-y-5">
      <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-text-main">Families</h1>
          <p className="text-sm text-text-muted">Group household members under one family and phone number.</p>
        </div>
        <button
          type="button"
          onClick={() => setModalOpen(true)}
          className="inline-flex items-center justify-center gap-2 px-4 py-2.5 rounded-xl bg-color-accent-purple text-white font-semibold cursor-pointer"
        >
          <MdAdd className="w-5 h-5" />
          Add family
        </button>
      </div>

      <div className="relative">
        <MdSearch className="w-5 h-5 text-text-muted absolute left-3.5 top-1/2 -translate-y-1/2" />
        <input
          type="text"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder="Search family, phone or area"
          className="w-full pl-10 pr-4 py-2.5 rounded-xl bg-bg-secondary border border-border-subtle text-text-main outline-none focus:border-color-accent-purple"
        />
      </div>

      {error && (
        <div className="p-3 rounded-xl border border-red-500/40 bg-red-500/10 text-red-400 text-sm">
          {error}
        </div>
      )}

      {loading ? (
        <div className="p-10 text-center text-sm text-text-muted">Loading families...</div>
      ) : families.length === 0 ? (
        <div className="rounded-2xl border border-border-subtle bg-bg-secondary p-10 text-center space-y-3">
          <MdGroups className="w-10 h-10 text-text-muted mx-auto" />
          <p className="text-base font-semibold text-text-main">No families yet</p>
          <p className="text-sm text-text-muted">Add a family to organize members, measurements, and balances.</p>
        </div>
      ) : (
        <div className="space-y-2.5">
          {families.map((f) => {
            const balance = paiseToRupees(f.balancePaise ?? 0);
            const memberCount = Number(f.memberCount ?? 0);
            return (
              <Link
                key={f.id}
                to={`/families/${f.id}`}
                className="flex items-center justify-between gap-4 p-4 rounded-xl border border-border-subtle bg-bg-secondary hover:bg-bg-card-hover transition-colors"
              >
                <div className="min-w-0">
                  <p className="text-base font-semibold text-text-main truncate">{f.family_name}</p>
                  <p className="text-sm text-text-muted truncate">
                    {[f.area, f.phone, `${memberCount} ${memberCount === 1 ? 'member' : 'members'}`]
                      .filter(Boolean)
                      .join(' • ')}
                  </p>
                </div>
                <div className="flex items-center gap-3 shrink-0">
                  <span className={`text-sm font-semibold ${balance > 0 ? 'text-red-400' : 'text-emerald-400'}`}>
                    {balance > 0 ? formatCurrency(balance) : 'Paid'}
                  </span>
                  <MdChevronRight className="w-5 h-5 text-text-muted" />
                </div>
              </Link>
            );
          })}
        </div>
      )}

      <Modal
        isOpen={modalOpen}
        onClose={() => { if (!saving) setModalOpen(false); }}
        title="Add family"
      >
        <form onSubmit={handleCreate} className="space-y-4">
          <div>
            <label className="block text-sm font-medium text-text-main mb-1">Family name *</label>
            <input
              required
              minLength={2}
              value={form.familyName}
              onChange={(e) => setForm((p) => ({ ...p, familyName: e.target.value }))}
              className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
              placeholder="e.g. Patel Family"
            />
          </div>
          <div>
            <label className="block text-sm font-medium text-text-main mb-1">Phone</label>
            <input
              value={form.phone}
              onChange={(e) => setForm((p) => ({ ...p, phone: e.target.value }))}
              className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
              placeholder="e.g. 9876543210"
            />
          </div>
          <div>
            <label className="block text-sm font-medium text-text-main mb-1">Area</label>
            <input
              value={form.area}
              onChange={(e) => setForm((p) => ({ ...p, area: e.target.value }))}
              className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
              placeholder="e.g. Navrangpura"
            />
          </div>
          <div>
            <label className="block text-sm font-medium text-text-main mb-1">Address</label>
            <textarea
              rows={2}
              value={form.address}
              onChange={(e) => setForm((p) => ({ ...p, address: e.target.value }))}
              className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
              placeholder="House no., street"
            />
          </div>
          <div className="flex justify-end gap-2 pt-2">
            <button
              type="button"
              onClick={() => setModalOpen(false)}
              className="px-4 py-2 rounded-xl border border-border-subtle text-text-main cursor-pointer"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={saving}
              className="px-4 py-2 rounded-xl bg-color-accent-purple text-white font-semibold cursor-pointer disabled:opacity-60"
            >
              {saving ? 'Saving...' : 'Save family'}
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
};

export default Families;
