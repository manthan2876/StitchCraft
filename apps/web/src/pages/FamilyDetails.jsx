import { useEffect, useState, useCallback } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { MdArrowBack, MdEdit, MdDelete, MdPersonAdd, MdAdd, MdChevronRight } from 'react-icons/md';
import { api } from '../services/api';
import { formatOrderCode, paiseToRupees, unwrapData } from '../utils/v3Formatters';
import { formatCurrency } from '../utils/formatters';
import Modal from '../components/common/Modal';

export const FamilyDetails = () => {
  const { id } = useParams();
  const navigate = useNavigate();

  const [household, setHousehold] = useState(null);
  const [members, setMembers] = useState([]);
  const [orders, setOrders] = useState([]);
  const [balancePaise, setBalancePaise] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const [editFamilyOpen, setEditFamilyOpen] = useState(false);
  const [familyForm, setFamilyForm] = useState({ familyName: '', phone: '', area: '', address: '' });

  const [memberModalOpen, setMemberModalOpen] = useState(false);
  const [editingMember, setEditingMember] = useState(null);
  const [memberForm, setMemberForm] = useState({ name: '', phone: '' });
  const [saving, setSaving] = useState(false);

  const loadFamily = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const res = await api.get(`/households/${id}`);
      const data = unwrapData(res);
      setHousehold(data?.household || null);
      setMembers(Array.isArray(data?.members) ? data.members : []);
      setOrders(Array.isArray(data?.orders) ? data.orders : []);
      setBalancePaise(Number(data?.balancePaise || 0));
    } catch (err) {
      setError(err?.message || 'Could not load family');
    } finally {
      setLoading(false);
    }
  }, [id]);

  useEffect(() => {
    loadFamily();
  }, [loadFamily]);

  const openEditFamily = () => {
    if (!household) return;
    setFamilyForm({
      familyName: household.family_name || '',
      phone: household.phone || '',
      area: household.area || '',
      address: household.address || '',
    });
    setEditFamilyOpen(true);
  };

  const handleSaveFamily = async (e) => {
    e.preventDefault();
    if (!household || familyForm.familyName.trim().length < 2) return;
    setSaving(true);
    try {
      await api.patch(`/households/${household.id}`, {
        version: household.version,
        familyName: familyForm.familyName.trim(),
        phone: familyForm.phone.trim(),
        area: familyForm.area.trim(),
        address: familyForm.address.trim(),
      });
      setEditFamilyOpen(false);
      await loadFamily();
    } catch (err) {
      setError(err?.message || 'Could not update family');
    } finally {
      setSaving(false);
    }
  };

  const handleDeleteFamily = async () => {
    if (!household) return;
    if (!window.confirm(`Delete "${household.family_name}"? Past records can be recovered later.`)) return;
    try {
      await api.delete(`/households/${household.id}`, { version: household.version });
      navigate('/families', { replace: true });
    } catch (err) {
      setError(err?.message || 'Could not delete family');
    }
  };

  const openAddMember = () => {
    setEditingMember(null);
    setMemberForm({ name: '', phone: '' });
    setMemberModalOpen(true);
  };

  const openEditMember = (m) => {
    setEditingMember(m);
    setMemberForm({ name: m.name || '', phone: m.phone || '' });
    setMemberModalOpen(true);
  };

  const handleSaveMember = async (e) => {
    e.preventDefault();
    if (memberForm.name.trim().length < 2) return;
    setSaving(true);
    try {
      if (editingMember) {
        await api.patch(`/customers/${editingMember.id}`, {
          version: editingMember.version,
          name: memberForm.name.trim(),
          phone: memberForm.phone.trim(),
        });
      } else {
        await api.post('/customers', {
          householdId: id,
          name: memberForm.name.trim(),
          phone: memberForm.phone.trim() || undefined,
        });
      }
      setMemberModalOpen(false);
      await loadFamily();
    } catch (err) {
      setError(err?.message || 'Could not save member');
    } finally {
      setSaving(false);
    }
  };

  const handleDeleteMember = async (m) => {
    if (!window.confirm(`Delete "${m.name}" from this family?`)) return;
    try {
      await api.delete(`/customers/${m.id}`, { version: m.version });
      await loadFamily();
    } catch (err) {
      setError(err?.message || 'Could not delete member');
    }
  };

  if (loading) return <div className="p-10 text-center text-sm text-text-muted">Loading family...</div>;
  if (!household) return <div className="p-10 text-center text-sm text-text-muted">Family not found.</div>;

  const balance = paiseToRupees(balancePaise);

  return (
    <div className="p-4 md:p-6 max-w-5xl mx-auto space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <Link
            to="/families"
            className="p-2 rounded-xl border border-border-subtle bg-bg-secondary text-text-main hover:bg-bg-card-hover"
          >
            <MdArrowBack className="w-5 h-5" />
          </Link>
          <div>
            <h1 className="text-2xl font-bold text-text-main">{household.family_name}</h1>
            <p className="text-sm text-text-muted">
              {[household.area, household.phone, household.address].filter(Boolean).join(' • ') || 'No contact info'}
            </p>
          </div>
        </div>
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={openEditFamily}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl border border-border-subtle bg-bg-secondary text-text-main cursor-pointer"
          >
            <MdEdit className="w-4 h-4" /> Edit
          </button>
          <button
            type="button"
            onClick={handleDeleteFamily}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl border border-red-500/40 text-red-400 cursor-pointer"
          >
            <MdDelete className="w-4 h-4" /> Delete
          </button>
          <Link
            to="/new-order"
            className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-color-accent-purple text-white font-semibold"
          >
            <MdAdd className="w-5 h-5" /> New order
          </Link>
        </div>
      </div>

      {error && (
        <div className="p-3 rounded-xl border border-red-500/40 bg-red-500/10 text-red-400 text-sm">
          {error}
        </div>
      )}

      <div className="p-4 rounded-xl border border-border-subtle bg-bg-secondary flex items-center justify-between">
        <span className="text-sm text-text-muted">Total family balance</span>
        <span className={`text-xl font-bold ${balance > 0 ? 'text-red-400' : 'text-emerald-400'}`}>
          {balance > 0 ? formatCurrency(balance) : 'Paid'}
        </span>
      </div>

      <section className="space-y-3">
        <div className="flex items-center justify-between">
          <h2 className="text-lg font-semibold text-text-main">Members ({members.length})</h2>
          <button
            type="button"
            onClick={openAddMember}
            className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl border border-border-subtle bg-bg-secondary text-text-main text-sm cursor-pointer"
          >
            <MdPersonAdd className="w-4 h-4" /> Add member
          </button>
        </div>
        {members.length === 0 ? (
          <p className="text-sm text-text-muted">No members added yet.</p>
        ) : (
          <div className="space-y-2">
            {members.map((m) => (
              <div
                key={m.id}
                className="flex items-center justify-between gap-3 p-3.5 rounded-xl border border-border-subtle bg-bg-secondary"
              >
                <Link to={`/customers/${m.id}`} className="min-w-0 flex-1">
                  <p className="font-semibold text-text-main truncate">{m.name}</p>
                  {m.phone && <p className="text-sm text-text-muted">{m.phone}</p>}
                </Link>
                <div className="flex items-center gap-1 shrink-0">
                  <button
                    type="button"
                    onClick={() => openEditMember(m)}
                    className="p-2 rounded-lg text-text-muted hover:text-text-main cursor-pointer"
                    title="Edit member"
                  >
                    <MdEdit className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() => handleDeleteMember(m)}
                    className="p-2 rounded-lg text-text-muted hover:text-red-400 cursor-pointer"
                    title="Delete member"
                  >
                    <MdDelete className="w-4 h-4" />
                  </button>
                  <Link to={`/customers/${m.id}`} className="p-2 text-text-muted">
                    <MdChevronRight className="w-5 h-5" />
                  </Link>
                </div>
              </div>
            ))}
          </div>
        )}
      </section>

      <section className="space-y-3">
        <h2 className="text-lg font-semibold text-text-main">Order history ({orders.length})</h2>
        {orders.length === 0 ? (
          <p className="text-sm text-text-muted">No orders yet for this family.</p>
        ) : (
          <div className="space-y-2">
            {orders.map((o) => (
              <Link
                key={o.id}
                to={`/orders/${o.id}`}
                className="flex items-center justify-between p-3.5 rounded-xl border border-border-subtle bg-bg-secondary hover:bg-bg-card-hover"
              >
                <div>
                  <p className="font-semibold text-text-main">{o.order_code || formatOrderCode(o.order_no)}</p>
                  <p className="text-sm text-text-muted">{o.ordered_on}</p>
                </div>
                <span className="font-semibold text-text-main">{formatCurrency(paiseToRupees(o.total_paise))}</span>
              </Link>
            ))}
          </div>
        )}
      </section>

      <Modal isOpen={editFamilyOpen} onClose={() => { if (!saving) setEditFamilyOpen(false); }} title="Edit family">
        <form onSubmit={handleSaveFamily} className="space-y-3">
          <input
            required
            minLength={2}
            value={familyForm.familyName}
            onChange={(e) => setFamilyForm((p) => ({ ...p, familyName: e.target.value }))}
            placeholder="Family name *"
            className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
          />
          <input
            value={familyForm.phone}
            onChange={(e) => setFamilyForm((p) => ({ ...p, phone: e.target.value }))}
            placeholder="Phone"
            className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
          />
          <input
            value={familyForm.area}
            onChange={(e) => setFamilyForm((p) => ({ ...p, area: e.target.value }))}
            placeholder="Area"
            className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
          />
          <textarea
            rows={2}
            value={familyForm.address}
            onChange={(e) => setFamilyForm((p) => ({ ...p, address: e.target.value }))}
            placeholder="Address"
            className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
          />
          <button
            type="submit"
            disabled={saving}
            className="w-full py-2.5 rounded-xl bg-color-accent-purple text-white font-semibold cursor-pointer"
          >
            {saving ? 'Saving...' : 'Save changes'}
          </button>
        </form>
      </Modal>

      <Modal
        isOpen={memberModalOpen}
        onClose={() => { if (!saving) setMemberModalOpen(false); }}
        title={editingMember ? 'Edit member' : 'Add member'}
      >
        <form onSubmit={handleSaveMember} className="space-y-3">
          <input
            required
            minLength={2}
            value={memberForm.name}
            onChange={(e) => setMemberForm((p) => ({ ...p, name: e.target.value }))}
            placeholder="Member name *"
            className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
          />
          <input
            value={memberForm.phone}
            onChange={(e) => setMemberForm((p) => ({ ...p, phone: e.target.value }))}
            placeholder="Own phone (optional)"
            className="w-full px-3.5 py-2.5 rounded-xl bg-bg-primary border border-border-subtle text-text-main"
          />
          <button
            type="submit"
            disabled={saving}
            className="w-full py-2.5 rounded-xl bg-color-accent-purple text-white font-semibold cursor-pointer"
          >
            {saving ? 'Saving...' : 'Save member'}
          </button>
        </form>
      </Modal>
    </div>
  );
};

export default FamilyDetails;
