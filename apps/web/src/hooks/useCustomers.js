import { useState, useEffect } from 'react';
import { api } from '../services/api';
import { normalizeCustomer, unwrapData } from '../services/v1Adapters';

export const useCustomers = () => {
  const [customers, setCustomers] = useState([]);
  const [searchQuery, setSearchQuery] = useState('');
  const [loading, setLoading] = useState(false);

  const fetchCustomers = async (search = '') => {
    setLoading(true);
    try {
      const qs = search ? `?q=${encodeURIComponent(search)}` : '';
      const res = await api.get(`/customers${qs}`);
      const rows = unwrapData(res)?.customers || [];
      setCustomers(rows.map(normalizeCustomer));
    } catch (err) {
      console.error('Failed to fetch customers:', err);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchCustomers(searchQuery);
  }, [searchQuery]);

  const addCustomer = async (customer) => {
    try {
      const res = await api.post('/customers', customer);
      const created = normalizeCustomer(unwrapData(res)?.customer);
      setCustomers((prev) => [created, ...prev]);
      return created;
    } catch (err) {
      console.error('Failed to add customer:', err);
      throw err;
    }
  };

  const updateCustomer = async (customerId, updates, version) => {
    try {
      const res = await api.patch(`/customers/${customerId}`, { ...updates, version });
      const updated = normalizeCustomer(unwrapData(res)?.customer);
      setCustomers((prev) =>
        prev.map((c) => (c.id === customerId ? updated : c))
      );
      return updated;
    } catch (err) {
      console.error('Failed to update customer:', err);
      throw err;
    }
  };

  return {
    customers,
    rawCustomers: customers,
    searchQuery,
    setSearchQuery,
    addCustomer,
    updateCustomer,
    loading,
    refreshCustomers: () => fetchCustomers(searchQuery),
  };
};
