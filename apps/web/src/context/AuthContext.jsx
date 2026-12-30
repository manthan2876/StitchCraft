import React, { createContext, useEffect, useState } from 'react';
import supabase from '../services/supabase';
import { assertApiUrl } from '../services/api';

export const AuthContext = createContext();

const normalizeMeResponse = (payload, fallbackEmail = '') => {
  const data = payload?.data ?? payload;
  const shop = data?.shop ?? null;
  const authUser = data?.user ?? {};
  const id = authUser.id || shop?.owner_id || null;
  return {
    id,
    email: authUser.email || fallbackEmail || '',
    name: shop?.owner_name || shop?.name || '',
    language: shop?.language || 'gu',
    shopId: shop?.id || null,
    shopName: shop?.name || '',
    purgeAfterAt: shop?.purge_after_at || null,
    shop,
  };
};

const fetchAppUser = async (token, fallbackEmail = '') => {
  const API_URL = assertApiUrl();
  const res = await fetch(`${API_URL}/me`, {
    method: 'GET',
    headers: { Authorization: `Bearer ${token}` },
    cache: 'no-store',
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const error = new Error(data?.error?.message || data?.message || 'Unable to load profile');
    error.status = res.status;
    throw error;
  }
  return normalizeMeResponse(data, fallbackEmail);
};

export const AuthProvider = ({ children }) => {
  const [user, setUser] = useState(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let active = true;
    let lastSyncedToken = null;

    const sync = async (token, fallbackEmail = '') => {
      if (!token || token === lastSyncedToken) return;
      lastSyncedToken = token;
      try {
        const profile = await fetchAppUser(token, fallbackEmail);
        if (active) setUser(profile);
      } catch (error) {
        if (active && error.status === 401) {
          lastSyncedToken = null;
          setUser(null);
          localStorage.removeItem('stitchcraft_user');
          await supabase.auth.signOut();
        }
      } finally {
        if (active) setLoading(false);
      }
    };

    supabase.auth.getSession().then(({ data: { session } }) => {
      if (!active) return;
      if (session?.access_token) {
        sync(session.access_token, session.user?.email || '').finally(() => {
          if (active) setLoading(false);
        });
      } else {
        localStorage.removeItem('stitchcraft_user');
        setLoading(false);
      }
    });

    const { data: { subscription } } = supabase.auth.onAuthStateChange((_event, session) => {
      if (!active) return;
      if (!session) {
        lastSyncedToken = null;
        setUser(null);
        localStorage.removeItem('stitchcraft_user');
        setLoading(false);
        return;
      }
      sync(session.access_token, session.user?.email || '').finally(() => {
        if (active) setLoading(false);
      });
    });

    return () => {
      active = false;
      subscription.unsubscribe();
    };
  }, []);

  const login = async (email, password) => {
    const { data, error } = await supabase.auth.signInWithPassword({
      email: email.trim(),
      password,
    });
    if (error) throw new Error(error.message);
    if (!data.session) throw new Error('Sign-in failed');
    const profile = await fetchAppUser(data.session.access_token, data.user?.email || email.trim());
    setUser(profile);
    localStorage.setItem('stitchcraft_user', JSON.stringify(profile));
    return profile;
  };

  const register = async (name, email, password, shopName, phone, address) => {
    const { data, error } = await supabase.auth.signUp({
      email: email.trim(),
      password,
      options: { data: { name, shopName, phone, address } },
    });
    if (error) throw new Error(error.message);

    if (!data.session) {
      throw new Error('Please check your email to verify your account before logging in.');
    }

    const API_URL = assertApiUrl();
    const res = await fetch(`${API_URL}/me/bootstrap`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${data.session.access_token}`,
      },
      body: JSON.stringify({
        ownerName: name,
        shopName: shopName || `${name}'s Shop`,
        phone,
        address,
      }),
      cache: 'no-store',
    });
    const registered = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(registered?.error?.message || registered?.message || 'Registration failed');

    const normalized = normalizeMeResponse(registered, data.user?.email || email.trim());
    setUser(normalized);
    localStorage.setItem('stitchcraft_user', JSON.stringify(normalized));
    return normalized;
  };

  const cancelDeletion = async () => {
    const { data: { session } } = await supabase.auth.getSession();
    if (!session?.access_token) return;
    const API_URL = assertApiUrl();
    const res = await fetch(`${API_URL}/me/cancel-deletion`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${session.access_token}` },
    });
    if (!res.ok) throw new Error('Unable to cancel deletion');
    const payload = await res.json();
    const shop = payload?.data?.shop;
    if (shop) {
      updateUser({ purgeAfterAt: null, shop });
    }
  };

  const logout = async () => {
    await supabase.auth.signOut();
    setUser(null);
    localStorage.removeItem('stitchcraft_user');
  };

  const forgotPassword = async (email) => {
    const redirectTo = `${window.location.origin}/reset-password`;
    const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo });
    if (error) throw error;
    return { success: true };
  };

  const resetPassword = async (newPassword) => {
    const { data, error } = await supabase.auth.updateUser({ password: newPassword });
    if (error) throw error;
    return data;
  };

  const updateUser = (updatedData) => {
    setUser((prev) => {
      if (!prev) return null;
      const newUser = { ...prev, ...updatedData };
      localStorage.setItem('stitchcraft_user', JSON.stringify(newUser));
      return newUser;
    });
  };

  return (
    <AuthContext.Provider value={{ user, login, logout, register, loading, updateUser, forgotPassword, resetPassword, cancelDeletion }}>
      {children}
    </AuthContext.Provider>
  );
};
