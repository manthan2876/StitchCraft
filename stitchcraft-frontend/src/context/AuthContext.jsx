import React, { createContext, useEffect, useState } from 'react';
import supabase from '../services/supabase';
import { assertApiUrl } from '../services/api';

export const AuthContext = createContext();

const fetchAppUser = async (token) => {
  const API_URL = assertApiUrl();
  const res = await fetch(`${API_URL}/auth/login`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${token}`,
    },
    body: JSON.stringify({}),
    cache: 'no-store',
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const error = new Error(data.message || 'Unable to load profile');
    error.status = res.status;
    throw error;
  }
  return data;
};

export const AuthProvider = ({ children }) => {
  const [user, setUser] = useState(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let active = true;

    const sync = async (token) => {
      try {
        const profile = await fetchAppUser(token);
        if (active) setUser(profile);
      } catch (error) {
        if (active && error.status === 401) {
          setUser(null);
          await supabase.auth.signOut();
        }
      } finally {
        if (active) setLoading(false);
      }
    };

    supabase.auth.getSession().then(({ data: { session } }) => {
      if (!active) return;
      if (session?.access_token) {
        sync(session.access_token).finally(() => {
          if (active) setLoading(false);
        });
      } else {
        setLoading(false);
      }
    });

    const { data: { subscription } } = supabase.auth.onAuthStateChange(
      (_event, session) => {
        if (!active) return;
        if (!session) {
          setUser(null);
          setLoading(false);
          return;
        }
        sync(session.access_token).finally(() => {
          if (active) setLoading(false);
        });
      },
    );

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
    const profile = await fetchAppUser(data.session.access_token);
    setUser(profile);
    localStorage.setItem('stitchcraft_user', JSON.stringify(profile));
    return profile;
  };

  const register = async (name, email, password, shopName, phone, address) => {
    const { data, error } = await supabase.auth.signUp({
      email: email.trim(),
      password,
      options: {
        data: { name, shopName, phone, address },
      },
    });
    if (error) throw new Error(error.message);

    if (!data.session) {
      throw new Error('Please check your email to verify your account before logging in.');
    }

    const API_URL = assertApiUrl();
    const res = await fetch(`${API_URL}/auth/register`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${data.session.access_token}`,
      },
      body: JSON.stringify({ name, email: email.trim().toLowerCase(), password, shopName, phone, address }),
      cache: 'no-store',
    });
    const registered = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(registered.message || 'Registration failed');

    setUser(registered);
    localStorage.setItem('stitchcraft_user', JSON.stringify(registered));
    return registered;
  };

  const logout = async () => {
    await supabase.auth.signOut();
    setUser(null);
    localStorage.removeItem('stitchcraft_user');
  };

  const forgotPassword = async (email) => {
    setLoading(true);
    try {
      const redirectTo = `${window.location.origin}/reset-password`;
      const { error } = await supabase.auth.resetPasswordForEmail(email, {
        redirectTo,
      });
      if (error) throw error;
      return { success: true };
    } finally {
      setLoading(false);
    }
  };

  const resetPassword = async (newPassword) => {
    const { data, error } = await supabase.auth.updateUser({
      password: newPassword,
    });
    if (error) throw error;
    return data;
  };

  const updateUser = (updatedData) => {
    setUser(prev => {
      if (!prev) return null;
      const newUser = { ...prev, ...updatedData };
      localStorage.setItem('stitchcraft_user', JSON.stringify(newUser));
      return newUser;
    });
  };

  return (
    <AuthContext.Provider value={{ user, login, logout, register, loading, updateUser, forgotPassword, resetPassword }}>
      {children}
    </AuthContext.Provider>
  );
};
