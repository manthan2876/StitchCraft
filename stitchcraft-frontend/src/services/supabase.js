import { createClient } from '@supabase/supabase-js';
import { api } from './api.js';

const supabaseUrl = (
    import.meta.env.VITE_SUPABASE_URL ||
    import.meta.env.NEXT_PUBLIC_SUPABASE_URL ||
    ''
).trim();
const supabaseAnonKey = (
    import.meta.env.VITE_SUPABASE_ANON_KEY ||
    import.meta.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ||
    import.meta.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_DEFAULT_KEY ||
    import.meta.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY ||
    ''
).trim();

if (!supabaseUrl || !supabaseAnonKey) {
    throw new Error(
        'Missing Supabase frontend config: set VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY (or connect the Vercel-Supabase integration for NEXT_PUBLIC_SUPABASE_URL / NEXT_PUBLIC_SUPABASE_ANON_KEY).'
    );
}

const supabase = createClient(
    supabaseUrl,
    supabaseAnonKey
);

const MAX_UPLOAD_BYTES = 10 * 1024 * 1024;

export const uploadToPrivateBucket = async (bucket, file) => {
    if (!file || typeof file.size !== 'number' || file.size <= 0) {
        throw new Error('Invalid file selected for upload');
    }
    if (file.size > MAX_UPLOAD_BYTES) {
        throw new Error('File size exceeds the 10MB upload limit');
    }

    const fileName = `${crypto.randomUUID()}-${file.name}`;

    const { signedUrl, path } = await api.post('/upload/get-upload-url', {
        bucketName: bucket,
        fileName,
        mimeType: file.type,
        fileSize: file.size,
    });

    const response = await fetch(signedUrl, {
        method: 'PUT',
        body: file,
        headers: { 'Content-Type': file.type }
    });

    if (!response.ok) throw new Error('Failed to upload file to storage');

    return path;
};

export const getSignedUrl = async (bucket, path) => {
    try {
        const token = localStorage.getItem('stitchcraft_token');
        if (!token) {
            return null;
        }

        const params = new URLSearchParams({ bucket, path });
        const response = await api.get(`/upload/view-url?${params.toString()}`);
        return response.signedUrl;
    } catch (err) {
        console.error('Error fetching signed URL:', err);
        return null;
    }
};

export default supabase;