/* lib/core/config/database_tables.dart */

const List<String> createTableStatements = [
  // Shop Table
  '''
  CREATE TABLE shop (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    address TEXT,
    owner_id TEXT,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL
  )
  ''',
  // Users Table
  '''
  CREATE TABLE users (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    phone TEXT NOT NULL,
    role TEXT NOT NULL,
    shop_id TEXT,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL,
    FOREIGN KEY (shop_id) REFERENCES shop (id) ON DELETE CASCADE
  )
  ''',
  // Customers Table
  '''
  CREATE TABLE customers (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    phone TEXT NOT NULL,
    email TEXT,
    photo_uri TEXT,
    physical_attributes TEXT, -- JSON
    soft_preferences TEXT,    -- JSON
    rating REAL,
    loyalty_points INTEGER,
    ltv REAL DEFAULT 0.0,
    shop_id TEXT,
    version INTEGER DEFAULT 1,
    sync_status INTEGER DEFAULT 1, -- 0: synced, 1: pending, 2: deleted_locally
    updated_at INTEGER NOT NULL
  )
  ''',
  // Measurements Table
  '''
  CREATE TABLE measurements (
    id TEXT PRIMARY KEY,
    customer_id TEXT NOT NULL,
    order_id TEXT,
    item_type TEXT NOT NULL,
    measurements_json TEXT NOT NULL, -- JSON
    measurement_date INTEGER NOT NULL,
    notes TEXT,
    shop_id TEXT,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL,
    measurement_mode TEXT DEFAULT "body",
    garment_type TEXT,
    stretch_factor INTEGER DEFAULT 0,
    FOREIGN KEY (customer_id) REFERENCES customers (id) ON DELETE CASCADE
  )
  ''',
  // Orders Table
  '''
  CREATE TABLE orders (
    id TEXT PRIMARY KEY,
    customer_id TEXT NOT NULL,
    customer_name TEXT NOT NULL,
    order_date INTEGER NOT NULL,
    due_date INTEGER,
    status TEXT NOT NULL,
    total_amount REAL NOT NULL,
    description TEXT,
    item_types TEXT, -- Comma-separated or JSON
    is_rush INTEGER DEFAULT 0,
    payment_method TEXT,
    labor_cost REAL DEFAULT 0.0,
    material_cost REAL DEFAULT 0.0,
    overhead_cost REAL DEFAULT 0.0,
    advance_amount REAL DEFAULT 0.0,
    style_attributes_json TEXT,
    fabric_photo_url TEXT,
    astar_required INTEGER DEFAULT 0,
    astar_source TEXT,
    astar_cost REAL DEFAULT 0.0,
    delegated_to_shop_id TEXT,
    delegated_to_shop_name TEXT,
    delegated_to_phone TEXT,
    delegation_status TEXT DEFAULT "none",
    origin_shop_name TEXT,
    origin_phone TEXT,
    delegated_notes TEXT,
    delegated_cost REAL DEFAULT 0.0,
    tag_no INTEGER,
    shop_id TEXT,
    version INTEGER DEFAULT 1,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL,
    FOREIGN KEY (customer_id) REFERENCES customers (id) ON DELETE CASCADE
  )
  ''',
  // Expenses Table
  '''
  CREATE TABLE expenses (
    id TEXT PRIMARY KEY,
    category TEXT NOT NULL,
    amount REAL NOT NULL,
    description TEXT,
    date INTEGER NOT NULL,
    type TEXT DEFAULT 'expense',
    shop_id TEXT,
    version INTEGER DEFAULT 1,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL
  )
  ''',
  // Inventory Table
  '''
  CREATE TABLE inventory (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    category TEXT NOT NULL,
    quantity REAL NOT NULL,
    unit_price REAL NOT NULL,
    low_stock_threshold REAL,
    shop_id TEXT,
    version INTEGER DEFAULT 1,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL
  )
  ''',
  // Repair Jobs Table
  '''
  CREATE TABLE repair_jobs (
    id TEXT PRIMARY KEY,
    customer_id TEXT NOT NULL,
    customer_name TEXT NOT NULL,
    service_type TEXT NOT NULL,
    complexity TEXT DEFAULT 'SIMPLE',
    defect_photo_url TEXT,
    price REAL NOT NULL,
    status TEXT DEFAULT 'pending',
    created_date INTEGER NOT NULL,
    completed_date INTEGER,
    notes TEXT,
    shop_id TEXT,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL,
    FOREIGN KEY (customer_id) REFERENCES customers (id) ON DELETE CASCADE
  )
  ''',
  // Lining Items Table
  '''
  CREATE TABLE lining_items (
    id TEXT PRIMARY KEY,
    order_id TEXT NOT NULL,
    material_type TEXT NOT NULL,
    source TEXT NOT NULL,
    unit_price REAL NOT NULL,
    quantity REAL NOT NULL,
    notes TEXT,
    shop_id TEXT,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL,
    FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
  )
  ''',
  // Gallery Items Table
  '''
  CREATE TABLE gallery_items (
    id TEXT PRIMARY KEY,
    image_url TEXT NOT NULL,
    fabric_tags TEXT,
    garment_tags TEXT,
    source TEXT DEFAULT 'USER_UPLOAD',
    reference_url TEXT,
    title TEXT,
    description TEXT,
    shop_id TEXT,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL
  )
  ''',
  // Shop Settings Table
  '''
  CREATE TABLE shop_settings (
    key TEXT PRIMARY KEY,
    value TEXT,
    updated_at INTEGER NOT NULL
  )
  ''',
  // Order Payments Table
  '''
  CREATE TABLE IF NOT EXISTS order_payments (
    id TEXT PRIMARY KEY,
    order_id TEXT NOT NULL,
    amount REAL NOT NULL,
    payment_method TEXT,
    date INTEGER NOT NULL,
    shop_id TEXT,
    version INTEGER DEFAULT 1,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL,
    FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
  )
  ''',
  // Mutation Outbox Table (Phase 2, 6.2)
  '''
  CREATE TABLE IF NOT EXISTS mutation_outbox (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    operation TEXT NOT NULL,
    payload TEXT NOT NULL,
    base_version INTEGER DEFAULT 1,
    client_mutation_id TEXT NOT NULL UNIQUE,
    status TEXT NOT NULL DEFAULT 'pending',
    retry_count INTEGER NOT NULL DEFAULT 0,
    last_error TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    -- Backward compatibility alias columns
    table_name TEXT,
    record_id TEXT,
    action TEXT,
    idempotency_key TEXT,
    attempts INTEGER DEFAULT 0,
    max_attempts INTEGER DEFAULT 5,
    next_retry INTEGER,
    conflict_state TEXT DEFAULT 'none'
  )
  ''',
  // Inventory Movements Table (Phase 3, 7.3)
  '''
  CREATE TABLE IF NOT EXISTS inventory_movements (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    inventory_item_id TEXT NOT NULL,
    order_id TEXT,
    movement_type TEXT NOT NULL,
    quantity REAL NOT NULL,
    previous_balance REAL NOT NULL,
    new_balance REAL NOT NULL,
    reference TEXT,
    reason TEXT,
    recorded_by TEXT,
    created_at TEXT NOT NULL,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL,
    FOREIGN KEY (inventory_item_id) REFERENCES inventory (id) ON DELETE CASCADE
  )
  ''',
  // Garments Table (solo-tailor redesign, Phase 3.2 / 5)
  '''
  CREATE TABLE IF NOT EXISTS garments (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    order_id TEXT NOT NULL,
    tag_no INTEGER NOT NULL,
    garment_type TEXT NOT NULL,
    due_date TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    urgent INTEGER DEFAULT 0,
    price_paise INTEGER DEFAULT 0,
    lining_paise INTEGER DEFAULT 0,
    alteration_count INTEGER DEFAULT 0,
    has_sample INTEGER DEFAULT 0,
    sample_returned_at TEXT,
    delivered_at TEXT,
    version INTEGER DEFAULT 1,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL
  )
  ''',
  // Garment Photos Table (solo-tailor redesign, Phase 3.2 / 5)
  '''
  CREATE TABLE IF NOT EXISTS garment_photos (
    id TEXT PRIMARY KEY,
    shop_id TEXT NOT NULL,
    garment_id TEXT NOT NULL,
    kind TEXT NOT NULL,
    storage_path TEXT NOT NULL,
    version INTEGER DEFAULT 1,
    sync_status INTEGER DEFAULT 1,
    updated_at INTEGER NOT NULL
  )
  ''',
];

const Map<int, List<String>> upgradeTableStatements = {
  2: [
    'ALTER TABLE orders ADD COLUMN labor_cost REAL DEFAULT 0.0',
    'ALTER TABLE orders ADD COLUMN overhead_cost REAL DEFAULT 0.0',
    'ALTER TABLE orders ADD COLUMN advance_amount REAL DEFAULT 0.0',
    'ALTER TABLE orders ADD COLUMN style_attributes_json TEXT',
    'ALTER TABLE customers ADD COLUMN ltv REAL DEFAULT 0.0',
  ],
  3: [
    '''
    CREATE TABLE IF NOT EXISTS shop (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      address TEXT,
      owner_id TEXT,
      sync_status INTEGER DEFAULT 1,
      updated_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS users (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      phone TEXT NOT NULL,
      role TEXT NOT NULL,
      shop_id TEXT,
      sync_status INTEGER DEFAULT 1,
      updated_at INTEGER NOT NULL,
      FOREIGN KEY (shop_id) REFERENCES shop (id) ON DELETE CASCADE
    )
    ''',
  ],
  4: [
    '''
    CREATE TABLE IF NOT EXISTS repair_jobs (
      id TEXT PRIMARY KEY,
      customer_id TEXT NOT NULL,
      customer_name TEXT NOT NULL,
      service_type TEXT NOT NULL,
      complexity TEXT DEFAULT 'SIMPLE',
      defect_photo_url TEXT,
      price REAL NOT NULL,
      status TEXT DEFAULT 'pending',
      created_date INTEGER NOT NULL,
      completed_date INTEGER,
      notes TEXT,
      sync_status INTEGER DEFAULT 1,
      updated_at INTEGER NOT NULL,
      FOREIGN KEY (customer_id) REFERENCES customers (id) ON DELETE CASCADE
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS lining_items (
      id TEXT PRIMARY KEY,
      order_id TEXT NOT NULL,
      material_type TEXT NOT NULL,
      source TEXT NOT NULL,
      unit_price REAL NOT NULL,
      quantity REAL NOT NULL,
      notes TEXT,
      sync_status INTEGER DEFAULT 1,
      updated_at INTEGER NOT NULL,
      FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS gallery_items (
      id TEXT PRIMARY KEY,
      image_url TEXT NOT NULL,
      fabric_tags TEXT,
      garment_tags TEXT,
      source TEXT DEFAULT 'USER_UPLOAD',
      reference_url TEXT,
      title TEXT,
      description TEXT,
      sync_status INTEGER DEFAULT 1,
      updated_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS shop_settings (
      key TEXT PRIMARY KEY,
      value TEXT,
      updated_at INTEGER NOT NULL
    )
    ''',
    'ALTER TABLE orders ADD COLUMN fabric_photo_url TEXT',
    'ALTER TABLE orders ADD COLUMN astar_required INTEGER DEFAULT 0',
    'ALTER TABLE orders ADD COLUMN astar_source TEXT',
    'ALTER TABLE orders ADD COLUMN astar_cost REAL DEFAULT 0.0',
    'ALTER TABLE measurements ADD COLUMN measurement_mode TEXT DEFAULT "body"',
    'ALTER TABLE measurements ADD COLUMN garment_type TEXT',
    'ALTER TABLE measurements ADD COLUMN stretch_factor INTEGER DEFAULT 0',
  ],
  6: [],
  7: [
    'ALTER TABLE orders ADD COLUMN delegated_cost REAL DEFAULT 0.0',
    'ALTER TABLE orders ADD COLUMN shop_id TEXT',
    'ALTER TABLE expenses ADD COLUMN shop_id TEXT',
    'ALTER TABLE order_payments ADD COLUMN shop_id TEXT',
    'ALTER TABLE customers ADD COLUMN shop_id TEXT',
    'ALTER TABLE inventory ADD COLUMN shop_id TEXT',
    'ALTER TABLE repair_jobs ADD COLUMN shop_id TEXT',
    'ALTER TABLE measurements ADD COLUMN shop_id TEXT',
    'ALTER TABLE lining_items ADD COLUMN shop_id TEXT',
    'ALTER TABLE gallery_items ADD COLUMN shop_id TEXT',
  ],
  9: [
    '''
    CREATE TABLE IF NOT EXISTS mutation_outbox (
      id TEXT PRIMARY KEY,
      table_name TEXT NOT NULL,
      record_id TEXT NOT NULL,
      action TEXT NOT NULL,
      payload TEXT NOT NULL,
      idempotency_key TEXT NOT NULL,
      attempts INTEGER DEFAULT 0,
      max_attempts INTEGER DEFAULT 5,
      next_retry INTEGER NOT NULL,
      last_error TEXT,
      base_version INTEGER DEFAULT 1,
      conflict_state TEXT DEFAULT 'none',
      status TEXT DEFAULT 'pending',
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
  ],
  10: [
    '''
    CREATE TABLE IF NOT EXISTS garments (
      id TEXT PRIMARY KEY,
      shop_id TEXT NOT NULL,
      order_id TEXT NOT NULL,
      tag_no INTEGER NOT NULL,
      garment_type TEXT NOT NULL,
      due_date TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'pending',
      urgent INTEGER DEFAULT 0,
      price_paise INTEGER DEFAULT 0,
      lining_paise INTEGER DEFAULT 0,
      alteration_count INTEGER DEFAULT 0,
      has_sample INTEGER DEFAULT 0,
      sample_returned_at TEXT,
      delivered_at TEXT,
      version INTEGER DEFAULT 1,
      sync_status INTEGER DEFAULT 1,
      updated_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS garment_photos (
      id TEXT PRIMARY KEY,
      shop_id TEXT NOT NULL,
      garment_id TEXT NOT NULL,
      kind TEXT NOT NULL,
      storage_path TEXT NOT NULL,
      version INTEGER DEFAULT 1,
      sync_status INTEGER DEFAULT 1,
      updated_at INTEGER NOT NULL
    )
    ''',
    'ALTER TABLE orders ADD COLUMN tag_no INTEGER',
    'ALTER TABLE orders ADD COLUMN garment_type TEXT',
    'ALTER TABLE orders ADD COLUMN urgent INTEGER DEFAULT 0',
    'ALTER TABLE orders ADD COLUMN has_sample INTEGER DEFAULT 0',
    'ALTER TABLE orders ADD COLUMN alteration_count INTEGER DEFAULT 0',
    'ALTER TABLE orders ADD COLUMN price_paise INTEGER DEFAULT 0',
    'ALTER TABLE orders ADD COLUMN lining_paise INTEGER DEFAULT 0',
    'ALTER TABLE orders ADD COLUMN sample_returned_at TEXT',
    'ALTER TABLE orders ADD COLUMN delivered_at TEXT',
  ],
};
