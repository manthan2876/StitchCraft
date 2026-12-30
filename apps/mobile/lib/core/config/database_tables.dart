/* lib/core/config/database_tables.dart */

/// Minimal, paise-only offline SQLite schema matching
/// docs/StitchCraft mobile app build document.md (Section 7).
const List<String> createTableStatements = [
  // Shop Table
  '''
  CREATE TABLE shop (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    phone TEXT,
    address TEXT,
    upi_id TEXT,
    daily_capacity INTEGER NOT NULL DEFAULT 3,
    change_seq INTEGER NOT NULL DEFAULT 0,
    version INTEGER NOT NULL DEFAULT 1,
    sync_status INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
  )
  ''',
  // Users Table (cached signed-in owner profile)
  '''
  CREATE TABLE users (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    phone TEXT NOT NULL,
    role TEXT NOT NULL,
    shop_id TEXT,
    sync_status INTEGER NOT NULL DEFAULT 1,
    updated_at INTEGER NOT NULL
  )
  ''',
  // Households (Families) Table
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
  // Customers (Family Members) Table
  '''
  CREATE TABLE customers (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    household_id TEXT,
    name TEXT NOT NULL,
    phone TEXT,
    email TEXT,
    address TEXT,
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
  // Measurements Table (values in inches)
  '''
  CREATE TABLE measurements (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    customer_id TEXT NOT NULL,
    garment_type TEXT NOT NULL,
    measurements_json TEXT NOT NULL,
    taken_on TEXT,
    notes TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY (customer_id) REFERENCES customers (id) ON DELETE CASCADE
  )
  ''',
  // Garment Catalogue Table (rate card)
  '''
  CREATE TABLE garment_catalog (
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
  // Orders Table (whole paise)
  '''
  CREATE TABLE orders (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    customer_id TEXT NOT NULL,
    order_number TEXT,
    tag_no INTEGER,
    ordered_on TEXT NOT NULL,
    total_paise INTEGER NOT NULL DEFAULT 0,
    notes TEXT,
    measurements_snapshot_json TEXT,
    cancelled_at INTEGER,
    cancel_resolution TEXT,
    cancel_note TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY (customer_id) REFERENCES customers (id) ON DELETE CASCADE
  )
  ''',
  // Garments Table (each physical piece has its own record; whole paise)
  '''
  CREATE TABLE garments (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    order_id TEXT NOT NULL,
    tag_no INTEGER NOT NULL,
    garment_type TEXT NOT NULL,
    due_date TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    urgent INTEGER NOT NULL DEFAULT 0,
    price_paise INTEGER NOT NULL DEFAULT 0,
    lining_paise INTEGER NOT NULL DEFAULT 0,
    alteration_count INTEGER NOT NULL DEFAULT 0,
    has_sample INTEGER NOT NULL DEFAULT 0,
    sample_returned_at INTEGER,
    delivered_at INTEGER,
    notes TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
  )
  ''',
  // Payments Table (immutable ledger; whole paise)
  '''
  CREATE TABLE payments (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    order_id TEXT NOT NULL,
    kind TEXT NOT NULL DEFAULT 'payment',
    amount_paise INTEGER NOT NULL,
    method TEXT,
    paid_at TEXT NOT NULL,
    reverses_id TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
  )
  ''',
  // Garment Photos Table
  '''
  CREATE TABLE garment_photos (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    garment_id TEXT NOT NULL,
    kind TEXT NOT NULL,
    storage_path TEXT NOT NULL,
    local_path TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    seq INTEGER NOT NULL DEFAULT 0,
    sync_status INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    FOREIGN KEY (garment_id) REFERENCES garments (id) ON DELETE CASCADE
  )
  ''',
  // Shop Settings (local key/value, including draft order & last sync seq)
  '''
  CREATE TABLE shop_settings (
    key TEXT PRIMARY KEY,
    value TEXT,
    updated_at INTEGER NOT NULL
  )
  ''',
  // Mutation Outbox Table (idempotent offline sync queue)
  '''
  CREATE TABLE mutation_outbox (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    operation TEXT NOT NULL,
    payload TEXT NOT NULL,
    base_version INTEGER NOT NULL DEFAULT 1,
    client_mutation_id TEXT NOT NULL UNIQUE,
    status TEXT NOT NULL DEFAULT 'pending',
    retry_count INTEGER NOT NULL DEFAULT 0,
    last_error TEXT,
    conflict_server_json TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
  )
  ''',
  // Performance indexes for offline-first queries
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
  'CREATE INDEX IF NOT EXISTS idx_photos_garment ON garment_photos (garment_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS idx_outbox_status ON mutation_outbox (status, created_at)',
];

/// Versioned upgrade statements for existing SQLCipher databases.
const Map<int, List<String>> upgradeTableStatements = {
  11: [
    '''
    CREATE TABLE IF NOT EXISTS households (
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
    '''
    CREATE TABLE IF NOT EXISTS garment_catalog (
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
    '''
    CREATE TABLE IF NOT EXISTS payments (
      id TEXT PRIMARY KEY,
      shop_id TEXT NOT NULL,
      order_id TEXT NOT NULL,
      kind TEXT NOT NULL DEFAULT 'payment',
      amount_paise INTEGER NOT NULL,
      method TEXT,
      paid_at TEXT NOT NULL,
      reverses_id TEXT,
      version INTEGER NOT NULL DEFAULT 1,
      seq INTEGER NOT NULL DEFAULT 0,
      sync_status INTEGER NOT NULL DEFAULT 1,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
    'ALTER TABLE customers ADD COLUMN household_id TEXT',
    'ALTER TABLE customers ADD COLUMN address TEXT',
    'ALTER TABLE customers ADD COLUMN notes TEXT',
    'ALTER TABLE customers ADD COLUMN seq INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE customers ADD COLUMN created_at INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE customers ADD COLUMN deleted_at INTEGER',
    'ALTER TABLE orders ADD COLUMN order_number TEXT',
    'ALTER TABLE orders ADD COLUMN ordered_on TEXT',
    'ALTER TABLE orders ADD COLUMN total_paise INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE orders ADD COLUMN notes TEXT',
    'ALTER TABLE orders ADD COLUMN measurements_snapshot_json TEXT',
    'ALTER TABLE orders ADD COLUMN cancelled_at INTEGER',
    'ALTER TABLE orders ADD COLUMN cancel_resolution TEXT',
    'ALTER TABLE orders ADD COLUMN cancel_note TEXT',
    'ALTER TABLE orders ADD COLUMN seq INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE orders ADD COLUMN created_at INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE orders ADD COLUMN deleted_at INTEGER',
    'ALTER TABLE garments ADD COLUMN notes TEXT',
    'ALTER TABLE garments ADD COLUMN seq INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE garments ADD COLUMN deleted_at INTEGER',
    'ALTER TABLE garment_photos ADD COLUMN local_path TEXT',
    'ALTER TABLE garment_photos ADD COLUMN seq INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE garment_photos ADD COLUMN deleted_at INTEGER',
    'ALTER TABLE mutation_outbox ADD COLUMN conflict_server_json TEXT',
    'DROP TABLE IF EXISTS repair_jobs',
    'DROP TABLE IF EXISTS inventory_movements',
    'DROP TABLE IF EXISTS inventory',
    'DROP TABLE IF EXISTS expenses',
    'DROP TABLE IF EXISTS lining_items',
    'DROP TABLE IF EXISTS gallery_items',
  ],
};
