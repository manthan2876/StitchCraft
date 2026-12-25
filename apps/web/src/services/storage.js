import { api } from './api.js';

const MAX_UPLOAD_BYTES = 10 * 1024 * 1024;

export const uploadToPrivateBucket = async (bucket, file) => {
  if (!file || typeof file.size !== 'number' || file.size <= 0) {
    throw new Error('Invalid file selected for upload');
  }
  if (file.size > MAX_UPLOAD_BYTES) {
    throw new Error('File size exceeds the 10MB upload limit');
  }

  const fileName = `${crypto.randomUUID()}-${file.name}`;

  const uploadPayload = await api.post('/uploads', {
    bucketName: bucket,
    fileName,
    mimeType: file.type,
    fileSize: file.size,
  });
  const { signedUrl, path } = uploadPayload?.data ?? uploadPayload;

  const response = await fetch(signedUrl, {
    method: 'PUT',
    body: file,
    headers: { 'Content-Type': file.type },
  });

  if (!response.ok) throw new Error('Failed to upload file to storage');

  return path;
};

export const getSignedUrl = async (bucket, path) => {
  try {
    const params = new URLSearchParams({ bucket, path });
    const response = await api.get(`/upload/view-url?${params.toString()}`);
    return response.signedUrl;
  } catch (err) {
    console.error('Error fetching signed URL:', err);
    return null;
  }
};
