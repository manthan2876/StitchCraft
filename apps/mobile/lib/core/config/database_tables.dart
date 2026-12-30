/* lib/core/config/database_tables.dart */

/// Clean StitchCraft v3 offline SQLite schema matching
/// supabase/migrations/20261231010000_stitchcraft_v3_schema.sql (9 tables)
/// plus local mutation_outbox and shop_settings.
const List<String> createTableStatements = [
  // 1. Shops Table (1 shop per owner)
  '''
  CREATE TABLE shops (
    id TEXT PRIMARY KEY,
    owner_id TEXT,
    owner_name TEXT,
    language TEXT NOT NULL DEFAULT 'gu',
    name TEXT NOT NULL,
    phone TEXT,
    address TEXT,
    upi_id TEXT,
    logo_path TEXT,
    daily_capacity INTEGER NOT NULL DEFAULT 3,
    last_order_no INTEGER NOT NULL DEFAULT 0,
    change_seq INTEGER NOT NULL DEFAULT 0,
    purge_after_at TEXT,
    created_at TEXT
  )
  ''',
  // 2. Households (Families) Table
  '''
  CREATE TABLE households (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    family_name TEXT NOT NULL,
    phone TEXT,
    address TEXT,
    area TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER
  )
  ''',
  // 3. Customers Table
  '''
  CREATE TABLE customers (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    household_id TEXT,
    name TEXT NOT NULL,
    phone TEXT,
    notes TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY (household_id) REFERENCES households (id) ON DELETE SET NULL
  )
  ''',
  // 4. Garment Types (Rate card & measurement templates)
  '''
  CREATE TABLE garment_types (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    name TEXT NOT NULL,
    default_price_paise INTEGER NOT NULL DEFAULT 0,
    measurement_fields_json TEXT NOT NULL DEFAULT '[]',
    sample_image_path TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER
  )
  ''',
  // 5. Measurements Table (JSONB key-merged data)
  '''
  CREATE TABLE measurements (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    customer_id TEXT NOT NULL,
    garment_type_id TEXT,
    data_json TEXT NOT NULL DEFAULT '{}',
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY (customer_id) REFERENCES customers (id) ON DELETE CASCADE,
    FOREIGN KEY (garment_type_id) REFERENCES garment_types (id) ON DELETE SET NULL
  )
  ''',
  // 6. Orders Table (totals derived dynamically from garments & payments)
  '''
  CREATE TABLE orders (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    customer_id TEXT NOT NULL,
    order_no INTEGER NOT NULL DEFAULT 0,
    ordered_on TEXT NOT NULL,
    notes TEXT,
    cancelled_at INTEGER,
    cancel_resolution TEXT,
    share_token_hash TEXT,
    share_expires_at INTEGER,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY (customer_id) REFERENCES customers (id) ON DELETE CASCADE
  )
  ''',
  // 7. Garments Table (3 photo path slots; no separate garment_photos table)
  '''
  CREATE TABLE garments (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    order_id TEXT NOT NULL,
    garment_type_id TEXT,
    type_name TEXT NOT NULL,
    measurements_json TEXT,
    due_date TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    urgent INTEGER NOT NULL DEFAULT 0,
    price_paise INTEGER NOT NULL DEFAULT 0,
    lining_paise INTEGER NOT NULL DEFAULT 0,
    alteration_count INTEGER NOT NULL DEFAULT 0,
    sample_returned_at INTEGER,
    delivered_at INTEGER,
    cloth_photo_path TEXT,
    sample_photo_path TEXT,
    design_photo_path TEXT,
    notes TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE,
    FOREIGN KEY (garment_type_id) REFERENCES garment_types (id) ON DELETE SET NULL
  )
  ''',
  // 8. Payments Table (append-only: payment | refund)
  '''
  CREATE TABLE payments (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    order_id TEXT NOT NULL,
    kind TEXT NOT NULL DEFAULT 'payment',
    amount_paise INTEGER NOT NULL,
    method TEXT NOT NULL DEFAULT 'cash',
    paid_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
  )
  ''',
  // 9. Local mirror of synced mutation ids
  '''
  CREATE TABLE sync_mutations (
    shop_id TEXT NOT NULL,
    mutation_id TEXT NOT NULL,
    response_json TEXT,
    created_at TEXT NOT NULL,
    PRIMARY KEY (shop_id, mutation_id)
  )
  ''',
  // Local key/value settings (last_sync_seq, draft state, etc.)
  '''
  CREATE TABLE shop_settings (
    key TEXT PRIMARY KEY,
    value TEXT,
    updated_at INTEGER NOT NULL
  )
  ''',
  // Local idempotent offline mutation outbox
  '''
  CREATE TABLE mutation_outbox (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    operation TEXT NOT NULL,
    payload TEXT NOT NULL,
    base_version INTEGER,
    client_mutation_id TEXT NOT NULL UNIQUE,
    status TEXT NOT NULL DEFAULT 'pending',
    retry_count INTEGER NOT NULL DEFAULT 0,
    last_error TEXT,
    conflict_server_json TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
  )
  ''',
  // Indexes
  'CREATE INDEX IF NOT EXISTS idx_households_shop ON households (shop_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS idx_customers_household ON customers (household_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS idx_customers_shop ON customers (shop_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS idx_measurements_customer ON measurements (customer_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS idx_orders_shop ON orders (shop_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS idx_orders_customer ON orders (customer_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS idx_garments_order ON garments (order_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS idx_garments_due_status ON garments (due_date, status) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS idx_payments_order ON payments (order_id)',
  'CREATE INDEX IF NOT EXISTS idx_payments_paid_at ON payments (paid_at)',
  'CREATE INDEX IF NOT EXISTS idx_outbox_status ON mutation_outbox (status, created_at)',
];

/// Clean reset statements when upgrading from any pre-v3 local SQLite schema.
const List<String> dropLegacyV2Tables = [
  'DROP TABLE IF EXISTS repair_jobs',
  'DROP TABLE IF EXISTS inventory_movements',
  'DROP TABLE IF EXISTS inventory',
  'DROP TABLE IF EXISTS expenses',
  'DROP TABLE IF EXISTS lining_items',
  'DROP TABLE IF EXISTS gallery_items',
  'DROP TABLE IF EXISTS garment_photos',
  'DROP TABLE IF EXISTS garment_catalog',
  'DROP TABLE IF EXISTS users',
  'DROP TABLE IF EXISTS shop',
  'DROP TABLE IF EXISTS payments',
  'DROP TABLE IF EXISTS garments',
  'DROP TABLE IF EXISTS orders',
  'DROP TABLE IF EXISTS measurements',
  'DROP TABLE IF EXISTS customers',
  'DROP TABLE IF EXISTS households',
  'DROP TABLE IF EXISTS garment_types',
  'DROP TABLE IF EXISTS shops',
  'DROP TABLE IF EXISTS sync_mutations',
  'DROP TABLE IF EXISTS mutation_outbox',
  'DROP TABLE IF EXISTS shop_settings',
];
