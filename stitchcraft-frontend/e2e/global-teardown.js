import { rm } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const authDirectory = path.join(path.dirname(fileURLToPath(import.meta.url)), '.auth');

export default async function globalTeardown() {
  await rm(authDirectory, { recursive: true, force: true });
}
