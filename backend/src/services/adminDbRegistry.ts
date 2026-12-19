import { maskEmailAddress } from './privacyScrubber.js';

export type AdminColumnType =
  | 'uuid'
  | 'text'
  | 'boolean'
  | 'integer'
  | 'number'
  | 'timestamptz'
  | 'enum';

export type AdminDeleteMode = 'none' | 'soft' | 'typed_confirm';
export type AdminFilterOp = 'eq' | 'neq' | 'ilike' | 'is_null' | 'not_null';
export type AdminTableCategory = 'users' | 'catalog' | 'moderation' | 'community' | 'activity';

export interface AdminColumnDef {
  readonly name: string;
  readonly quoted: string;
  readonly label: string;
  readonly type: AdminColumnType;
  readonly enumValues?: readonly string[];
  readonly nullable?: boolean;
  readonly maxLength?: number;
  readonly min?: number;
  readonly max?: number;
  readonly pattern?: RegExp;
  readonly httpsOnly?: boolean;
  readonly editable: boolean;
  readonly creatable: boolean;
  readonly requiredOnCreate?: boolean;
  readonly searchable: boolean;
  readonly filterable: boolean;
  readonly sortable: boolean;
  readonly maskedInList?: boolean;
}

export interface AdminTableDef {
  readonly name: string;
  readonly quotedTable: string;
  readonly label: string;
  readonly description: string;
  readonly category: AdminTableCategory;
  readonly primaryKey: {
    readonly name: string;
    readonly quoted: string;
    readonly type: 'uuid' | 'text' | 'bigint';
    readonly pattern?: RegExp;
  };
  readonly defaultSort: {
    readonly column: string;
    readonly quoted: string;
    readonly direction: 'DESC' | 'ASC';
    readonly type: 'timestamptz' | 'bigint' | 'text';
  };
  readonly sensitiveRead: boolean;
  readonly canCreate: boolean;
  readonly canUpdate: boolean;
  readonly deleteMode: AdminDeleteMode;
  readonly softDeleteSetSql?: string;
  readonly softDeleteLabel?: string;
  readonly cacheInvalidationPrefixes?: readonly string[];
  readonly invalidateUserCacheOnUpdate?: boolean;
  readonly columns: readonly AdminColumnDef[];
}

export const EXCLUDED_SENSITIVE_TABLES = Object.freeze([
  'auth_refresh_tokens',
  'auth_identities',
  'academic_email_otps',
  'strava_oauth_tokens',
  'user_fcm_tokens',
  'cloud_session_backups',
  'student_verifications',
  'admin_audit_logs',
  'admin_sessions',
  'admin_mfa_factors',
] as const);

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const TRAIL_ID_RE = /^[a-z0-9]+(?:_[a-z0-9]+)*$/;
const SLUG_ID_RE = /^[a-z0-9][a-z0-9_-]{1,79}$/;
const SAFE_SQL_IDENT_RE = /^[a-z_][a-z0-9_]*$/;

function col(def: Omit<AdminColumnDef, 'quoted'>): AdminColumnDef {
  if (!SAFE_SQL_IDENT_RE.test(def.name)) {
    throw new Error(`Unsafe column identifier in allowlist: ${def.name}`);
  }
  return Object.freeze({
    ...def,
    quoted: `"${def.name}"`,
  });
}

function table(def: Omit<AdminTableDef, 'quotedTable'>): AdminTableDef {
  if (!SAFE_SQL_IDENT_RE.test(def.name)) {
    throw new Error(`Unsafe table identifier in allowlist: ${def.name}`);
  }
  if (!SAFE_SQL_IDENT_RE.test(def.primaryKey.name)) {
    throw new Error(`Unsafe PK identifier in allowlist: ${def.primaryKey.name}`);
  }
  if (!SAFE_SQL_IDENT_RE.test(def.defaultSort.column)) {
    throw new Error(`Unsafe sort identifier in allowlist: ${def.defaultSort.column}`);
  }
  return Object.freeze({
    ...def,
    quotedTable: `"public"."${def.name}"`,
    columns: Object.freeze(def.columns),
  });
}

export const ADMIN_DB_TABLES: readonly AdminTableDef[] = Object.freeze([
  table({
    name: 'profiles',
    label: 'Users (profiles)',
    description:
      'Akun pengguna Hiqeo. Kolom sensitif (password_hash, public_key, fcm_token) dikecualikan; editor terbatas pada role, tier Plus, dan status verifikasi.',
    category: 'users',
    primaryKey: { name: 'id', quoted: '"id"', type: 'uuid' },
    defaultSort: { column: 'created_at', quoted: '"created_at"', direction: 'DESC', type: 'timestamptz' },
    sensitiveRead: true,
    canCreate: false,
    canUpdate: true,
    deleteMode: 'none',
    cacheInvalidationPrefixes: ['leaderboard:'],
    invalidateUserCacheOnUpdate: true,
    columns: [
      col({ name: 'id', label: 'User ID', type: 'uuid', editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'username', label: 'Username', type: 'text', nullable: true, editable: false, creatable: false, searchable: true, filterable: true, sortable: true }),
      col({ name: 'full_name', label: 'Nama Lengkap', type: 'text', nullable: true, editable: false, creatable: false, searchable: true, filterable: false, sortable: false }),
      col({ name: 'email', label: 'Email', type: 'text', nullable: true, editable: false, creatable: false, searchable: true, filterable: false, sortable: false, maskedInList: true }),
      col({ name: 'role', label: 'Role', type: 'enum', enumValues: ['user', 'moderator', 'admin'], editable: true, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'is_plus', label: 'Hiqeo Plus', type: 'boolean', editable: true, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'plus_plan_id', label: 'Tier / Plan', type: 'text', maxLength: 64, editable: true, creatable: false, searchable: true, filterable: true, sortable: true }),
      col({ name: 'plus_expires_at', label: 'Plus Berakhir', type: 'timestamptz', nullable: true, editable: true, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'is_official', label: 'Official Badge', type: 'boolean', editable: true, creatable: false, searchable: false, filterable: true, sortable: false }),
      col({ name: 'stats_visibility', label: 'Visibilitas Statistik', type: 'enum', enumValues: ['everyone', 'friends', 'none'], editable: true, creatable: false, searchable: false, filterable: true, sortable: false }),
      col({ name: 'student_verified_at', label: 'Verified Mahasiswa', type: 'timestamptz', nullable: true, editable: true, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'student_verification_method', label: 'Metode Verifikasi', type: 'enum', enumValues: ['manual_ktm', 'academic_email_otp'], nullable: true, editable: true, creatable: false, searchable: false, filterable: true, sortable: false }),
      col({ name: 'student_institution_domain', label: 'Institusi / Domain', type: 'text', nullable: true, maxLength: 160, editable: true, creatable: false, searchable: true, filterable: false, sortable: false }),
      col({ name: 'last_seen_at', label: 'Terakhir Aktif', type: 'timestamptz', nullable: true, editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
      col({ name: 'created_at', label: 'Dibuat', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
      col({ name: 'updated_at', label: 'Diperbarui', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
    ],
  }),
  table({
    name: 'mountain_trail_guides',
    label: 'Jalur Gunung (trails)',
    description: 'Katalog gunung dan jalur resmi Hiqeo, status buka/tutup, HTM, dan verifikasi lapangan.',
    category: 'catalog',
    primaryKey: { name: 'trail_id', quoted: '"trail_id"', type: 'text', pattern: TRAIL_ID_RE },
    defaultSort: { column: 'updated_at', quoted: '"updated_at"', direction: 'DESC', type: 'timestamptz' },
    sensitiveRead: false,
    canCreate: true,
    canUpdate: true,
    deleteMode: 'typed_confirm',
    cacheInvalidationPrefixes: ['catalog:mountains:'],
    columns: [
      col({ name: 'trail_id', label: 'Trail ID', type: 'text', maxLength: 120, pattern: TRAIL_ID_RE, editable: false, creatable: true, requiredOnCreate: true, searchable: true, filterable: true, sortable: true }),
      col({ name: 'mountain_name', label: 'Nama Gunung', type: 'text', maxLength: 160, editable: true, creatable: true, requiredOnCreate: true, searchable: true, filterable: true, sortable: true }),
      col({ name: 'route_name', label: 'Nama Jalur', type: 'text', maxLength: 160, editable: true, creatable: true, requiredOnCreate: true, searchable: true, filterable: true, sortable: true }),
      col({ name: 'gpx_filename', label: 'File GPX', type: 'text', maxLength: 260, editable: true, creatable: true, requiredOnCreate: true, searchable: true, filterable: false, sortable: false }),
      col({ name: 'trail_status', label: 'Status Jalur', type: 'enum', enumValues: ['open', 'restricted', 'closed'], editable: true, creatable: true, searchable: false, filterable: true, sortable: true }),
      col({ name: 'trail_status_note', label: 'Catatan Status', type: 'text', nullable: true, maxLength: 500, editable: true, creatable: true, searchable: false, filterable: false, sortable: false }),
      col({ name: 'difficulty_level', label: 'Kesulitan', type: 'enum', enumValues: ['pemula', 'menengah', 'mahir'], nullable: true, editable: true, creatable: true, searchable: false, filterable: true, sortable: false }),
      col({ name: 'beginner_friendly', label: 'Ramah Pemula', type: 'boolean', nullable: true, editable: true, creatable: true, searchable: false, filterable: true, sortable: false }),
      col({ name: 'distance_km', label: 'Jarak (km)', type: 'number', nullable: true, min: 0, max: 500, editable: true, creatable: true, searchable: false, filterable: false, sortable: true }),
      col({ name: 'max_elevation_m', label: 'Puncak (mdpl)', type: 'integer', nullable: true, min: 0, max: 9000, editable: true, creatable: true, searchable: false, filterable: false, sortable: true }),
      col({ name: 'elevation_gain_m', label: 'Gain (m)', type: 'integer', nullable: true, min: 0, max: 15000, editable: true, creatable: true, searchable: false, filterable: false, sortable: false }),
      col({ name: 'htm_estimate', label: 'Estimasi HTM', type: 'text', nullable: true, maxLength: 160, editable: true, creatable: true, searchable: false, filterable: false, sortable: false }),
      col({ name: 'booking_type', label: 'Tipe Booking', type: 'enum', enumValues: ['online', 'onsite', 'both'], nullable: true, editable: true, creatable: true, searchable: false, filterable: true, sortable: false }),
      col({ name: 'booking_url', label: 'URL Booking (HTTPS)', type: 'text', nullable: true, maxLength: 500, httpsOnly: true, editable: true, creatable: true, searchable: false, filterable: false, sortable: false }),
      col({ name: 'guide_policy', label: 'Kebijakan Pemandu', type: 'enum', enumValues: ['optional', 'recommended', 'mandatory'], nullable: true, editable: true, creatable: true, searchable: false, filterable: true, sortable: false }),
      col({ name: 'verified_at', label: 'Terverifikasi', type: 'timestamptz', nullable: true, editable: true, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'updated_at', label: 'Diperbarui', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
    ],
  }),
  table({
    name: 'tourism_spots',
    label: 'Destinasi Alam (tourism_spots)',
    description: 'Lokasi wisata alam dan titik eksplorasi. Aksi hapus memakai soft-delete (nonaktifkan destinasi).',
    category: 'catalog',
    primaryKey: { name: 'id', quoted: '"id"', type: 'text', pattern: SLUG_ID_RE },
    defaultSort: { column: 'updated_at', quoted: '"updated_at"', direction: 'DESC', type: 'timestamptz' },
    sensitiveRead: false,
    canCreate: true,
    canUpdate: true,
    deleteMode: 'soft',
    softDeleteSetSql: `"is_active" = false, "open_status" = 'closed', "updated_at" = now()`,
    softDeleteLabel: 'Nonaktifkan Destinasi (Soft Delete)',
    columns: [
      col({ name: 'id', label: 'Spot ID', type: 'text', maxLength: 80, pattern: SLUG_ID_RE, editable: false, creatable: true, requiredOnCreate: true, searchable: true, filterable: true, sortable: true }),
      col({ name: 'name', label: 'Nama', type: 'text', maxLength: 160, editable: true, creatable: true, requiredOnCreate: true, searchable: true, filterable: false, sortable: true }),
      col({ name: 'region', label: 'Wilayah', type: 'text', maxLength: 120, editable: true, creatable: true, requiredOnCreate: true, searchable: true, filterable: true, sortable: true }),
      col({ name: 'province', label: 'Provinsi', type: 'text', nullable: true, maxLength: 120, editable: true, creatable: true, searchable: true, filterable: true, sortable: false }),
      col({ name: 'category', label: 'Kategori', type: 'text', maxLength: 80, editable: true, creatable: true, requiredOnCreate: true, searchable: true, filterable: true, sortable: true }),
      col({ name: 'lat', label: 'Latitude', type: 'number', nullable: true, min: -90, max: 90, editable: true, creatable: true, searchable: false, filterable: false, sortable: false }),
      col({ name: 'lon', label: 'Longitude', type: 'number', nullable: true, min: -180, max: 180, editable: true, creatable: true, searchable: false, filterable: false, sortable: false }),
      col({ name: 'elevation_m', label: 'Elevasi (m)', type: 'integer', nullable: true, min: 0, max: 9000, editable: true, creatable: true, searchable: false, filterable: false, sortable: true }),
      col({ name: 'htm_estimate', label: 'HTM', type: 'text', nullable: true, maxLength: 160, editable: true, creatable: true, searchable: false, filterable: false, sortable: false }),
      col({ name: 'open_status', label: 'Status Buka', type: 'enum', enumValues: ['open', 'restricted', 'closed'], editable: true, creatable: true, searchable: false, filterable: true, sortable: true }),
      col({ name: 'summary', label: 'Ringkasan', type: 'text', nullable: true, maxLength: 1000, editable: true, creatable: true, searchable: false, filterable: false, sortable: false }),
      col({ name: 'is_active', label: 'Aktif', type: 'boolean', editable: true, creatable: true, searchable: false, filterable: true, sortable: true }),
      col({ name: 'updated_at', label: 'Diperbarui', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
    ],
  }),
  table({
    name: 'subscription_history',
    label: 'Langganan (subscriptions)',
    description: 'Riwayat paket langganan Hiqeo Plus. Catatan tidak dapat dihapus permanen untuk menjaga rekam transaksi.',
    category: 'users',
    primaryKey: { name: 'id', quoted: '"id"', type: 'uuid' },
    defaultSort: { column: 'created_at', quoted: '"created_at"', direction: 'DESC', type: 'timestamptz' },
    sensitiveRead: true,
    canCreate: true,
    canUpdate: true,
    deleteMode: 'none',
    columns: [
      col({ name: 'id', label: 'Subscription ID', type: 'uuid', editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'user_id', label: 'User ID', type: 'uuid', editable: false, creatable: true, requiredOnCreate: true, searchable: false, filterable: true, sortable: false }),
      col({ name: 'plan_id', label: 'Plan ID', type: 'text', maxLength: 64, editable: true, creatable: true, requiredOnCreate: true, searchable: true, filterable: true, sortable: true }),
      col({ name: 'plan_title', label: 'Nama Paket', type: 'text', nullable: true, maxLength: 120, editable: true, creatable: true, searchable: true, filterable: false, sortable: false }),
      col({ name: 'status', label: 'Status', type: 'enum', enumValues: ['active', 'expired', 'cancelled', 'grace', 'refunded'], editable: true, creatable: true, searchable: false, filterable: true, sortable: true }),
      col({ name: 'started_at', label: 'Mulai', type: 'timestamptz', editable: true, creatable: true, searchable: false, filterable: false, sortable: true }),
      col({ name: 'expires_at', label: 'Berakhir', type: 'timestamptz', nullable: true, editable: true, creatable: true, searchable: false, filterable: true, sortable: true }),
      col({ name: 'created_at', label: 'Dibuat', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
    ],
  }),
  table({
    name: 'user_reports',
    label: 'Laporan Moderasi (user_reports)',
    description: 'Laporan akun, chat, bug, dan Jejak. Hapus lunak akan menandai laporan sebagai dismissed.',
    category: 'moderation',
    primaryKey: { name: 'id', quoted: '"id"', type: 'uuid' },
    defaultSort: { column: 'created_at', quoted: '"created_at"', direction: 'DESC', type: 'timestamptz' },
    sensitiveRead: true,
    canCreate: false,
    canUpdate: true,
    deleteMode: 'soft',
    softDeleteSetSql: `"status" = 'dismissed', "updated_at" = now()`,
    softDeleteLabel: 'Tutup Laporan (Dismiss)',
    columns: [
      col({ name: 'id', label: 'Report ID', type: 'uuid', editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'reporter_id', label: 'Pelapor', type: 'uuid', editable: false, creatable: false, searchable: false, filterable: true, sortable: false }),
      col({ name: 'target_user_id', label: 'Target User', type: 'uuid', nullable: true, editable: false, creatable: false, searchable: false, filterable: true, sortable: false }),
      col({ name: 'category', label: 'Kategori', type: 'enum', enumValues: ['account', 'chat', 'bug', 'jejak'], editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'status', label: 'Status', type: 'enum', enumValues: ['open', 'in_review', 'resolved', 'dismissed'], editable: true, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'reason', label: 'Alasan', type: 'text', maxLength: 500, editable: false, creatable: false, searchable: true, filterable: false, sortable: false }),
      col({ name: 'admin_notes', label: 'Catatan Admin', type: 'text', nullable: true, maxLength: 2000, editable: true, creatable: false, searchable: true, filterable: false, sortable: false }),
      col({ name: 'target_ref', label: 'Referensi', type: 'text', nullable: true, editable: false, creatable: false, searchable: true, filterable: false, sortable: false }),
      col({ name: 'created_at', label: 'Dibuat', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
      col({ name: 'updated_at', label: 'Diperbarui', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
    ],
  }),
  table({
    name: 'jejak_posts',
    label: 'Postingan Jejak (jejak_posts)',
    description: 'Moderasi visibilitas dan soft-delete postingan sosial Jejak.',
    category: 'community',
    primaryKey: { name: 'id', quoted: '"id"', type: 'uuid' },
    defaultSort: { column: 'created_at', quoted: '"created_at"', direction: 'DESC', type: 'timestamptz' },
    sensitiveRead: false,
    canCreate: false,
    canUpdate: true,
    deleteMode: 'soft',
    softDeleteSetSql: `"deleted_at" = now(), "is_hidden" = true, "updated_at" = now()`,
    softDeleteLabel: 'Arsipkan Postingan (Soft Delete)',
    columns: [
      col({ name: 'id', label: 'Post ID', type: 'uuid', editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'author_id', label: 'Author ID', type: 'uuid', editable: false, creatable: false, searchable: false, filterable: true, sortable: false }),
      col({ name: 'caption', label: 'Caption', type: 'text', editable: false, creatable: false, searchable: true, filterable: false, sortable: false }),
      col({ name: 'mountain_name', label: 'Gunung', type: 'text', nullable: true, editable: false, creatable: false, searchable: true, filterable: true, sortable: false }),
      col({ name: 'visibility', label: 'Visibilitas', type: 'enum', enumValues: ['public', 'friends'], editable: true, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'reports_count', label: 'Laporan', type: 'integer', editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'is_hidden', label: 'Disembunyikan', type: 'boolean', editable: true, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'deleted_at', label: 'Dihapus Lunak', type: 'timestamptz', nullable: true, editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'created_at', label: 'Dibuat', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
    ],
  }),
  table({
    name: 'communities',
    label: 'Komunitas (communities)',
    description: 'Daftar ruang komunitas pendakian Hiqeo.',
    category: 'community',
    primaryKey: { name: 'id', quoted: '"id"', type: 'uuid' },
    defaultSort: { column: 'created_at', quoted: '"created_at"', direction: 'DESC', type: 'timestamptz' },
    sensitiveRead: false,
    canCreate: false,
    canUpdate: true,
    deleteMode: 'typed_confirm',
    columns: [
      col({ name: 'id', label: 'Community ID', type: 'uuid', editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'name', label: 'Nama Komunitas', type: 'text', maxLength: 80, editable: true, creatable: false, searchable: true, filterable: true, sortable: true }),
      col({ name: 'description', label: 'Deskripsi', type: 'text', nullable: true, maxLength: 1000, editable: true, creatable: false, searchable: true, filterable: false, sortable: false }),
      col({ name: 'owner_id', label: 'Pemilik', type: 'uuid', editable: false, creatable: false, searchable: false, filterable: true, sortable: false }),
      col({ name: 'member_count', label: 'Anggota', type: 'integer', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
      col({ name: 'last_message_at', label: 'Pesan Terakhir', type: 'timestamptz', nullable: true, editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
      col({ name: 'created_at', label: 'Dibuat', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
    ],
  }),
  table({
    name: 'blocked_terms',
    label: 'Filter Username (blocked_terms)',
    description: 'Daftar kata terlarang untuk moderasi pendaftaran username.',
    category: 'moderation',
    primaryKey: { name: 'id', quoted: '"id"', type: 'bigint' },
    defaultSort: { column: 'id', quoted: '"id"', direction: 'DESC', type: 'bigint' },
    sensitiveRead: false,
    canCreate: true,
    canUpdate: true,
    deleteMode: 'typed_confirm',
    columns: [
      col({ name: 'id', label: 'ID', type: 'integer', editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'term', label: 'Kata Terlarang', type: 'text', maxLength: 80, editable: true, creatable: true, requiredOnCreate: true, searchable: true, filterable: true, sortable: true }),
      col({ name: 'category', label: 'Kategori', type: 'text', maxLength: 64, editable: true, creatable: true, requiredOnCreate: true, searchable: true, filterable: true, sortable: true }),
      col({ name: 'match_mode', label: 'Mode Cocok', type: 'enum', enumValues: ['exact', 'substring'], editable: true, creatable: true, requiredOnCreate: true, searchable: false, filterable: true, sortable: true }),
      col({ name: 'created_at', label: 'Dibuat', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
    ],
  }),
  table({
    name: 'hike_sessions',
    label: 'Sesi Aktivitas (hike_sessions)',
    description: 'Audit integritas sesi pendakian dan kelayakan leaderboard tanpa menyentuh payload GPS mentah.',
    category: 'activity',
    primaryKey: {
      name: 'id',
      quoted: '"id"',
      type: 'text',
      pattern: /^[A-Za-z0-9_.:-]{1,128}$/,
    },
    defaultSort: { column: 'created_at', quoted: '"created_at"', direction: 'DESC', type: 'timestamptz' },
    sensitiveRead: false,
    canCreate: false,
    canUpdate: true,
    deleteMode: 'typed_confirm',
    cacheInvalidationPrefixes: ['leaderboard:'],
    columns: [
      col({ name: 'id', label: 'Session ID', type: 'text', maxLength: 128, editable: false, creatable: false, searchable: true, filterable: true, sortable: true }),
      col({ name: 'user_id', label: 'User ID', type: 'uuid', editable: false, creatable: false, searchable: false, filterable: true, sortable: false }),
      col({ name: 'mountain_name', label: 'Gunung', type: 'text', nullable: true, editable: false, creatable: false, searchable: true, filterable: true, sortable: true }),
      col({ name: 'trail_name', label: 'Jalur', type: 'text', nullable: true, editable: false, creatable: false, searchable: true, filterable: false, sortable: false }),
      col({ name: 'activity_type', label: 'Aktivitas', type: 'enum', enumValues: ['hiking', 'jogging'], editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'source', label: 'Sumber', type: 'enum', enumValues: ['hiqeo', 'strava'], editable: false, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'distance_m', label: 'Jarak (m)', type: 'number', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
      col({ name: 'moving_seconds', label: 'Durasi (dtk)', type: 'integer', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
      col({ name: 'max_elevation_m', label: 'Elevasi Maks (m)', type: 'number', nullable: true, editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
      col({ name: 'reached_summit', label: 'Sampai Puncak', type: 'boolean', editable: true, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'leaderboard_eligible', label: 'Layak Leaderboard', type: 'boolean', editable: true, creatable: false, searchable: false, filterable: true, sortable: true }),
      col({ name: 'started_at', label: 'Mulai', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
      col({ name: 'created_at', label: 'Disinkronkan', type: 'timestamptz', editable: false, creatable: false, searchable: false, filterable: false, sortable: true }),
    ],
  }),
]);

export const ADMIN_DB_TABLE_MAP = new Map<string, AdminTableDef>(
  ADMIN_DB_TABLES.map((t) => [t.name, t]),
);

export function getAllowlistedTable(name: string): AdminTableDef | null {
  return ADMIN_DB_TABLE_MAP.get(name) ?? null;
}

export function getTableColumn(tableDef: AdminTableDef, colName: string): AdminColumnDef | null {
  return tableDef.columns.find((c) => c.name === colName) ?? null;
}

export function getSelectColumnListSql(tableDef: AdminTableDef): string {
  return tableDef.columns.map((c) => c.quoted).join(', ');
}

export function validatePrimaryKeyValue(
  tableDef: AdminTableDef,
  rawId: string,
): { ok: true; value: string } | { ok: false; message: string } {
  const trimmed = rawId.trim();
  if (!trimmed || trimmed.length > 160) {
    return { ok: false, message: 'Format primary key tidak valid.' };
  }
  if (tableDef.primaryKey.type === 'uuid') {
    if (!UUID_RE.test(trimmed)) {
      return { ok: false, message: `ID untuk ${tableDef.name} harus berupa UUID valid.` };
    }
    return { ok: true, value: trimmed.toLowerCase() };
  }
  if (tableDef.primaryKey.type === 'bigint') {
    if (!/^\d{1,18}$/.test(trimmed)) {
      return { ok: false, message: `ID untuk ${tableDef.name} harus berupa bilangan bulat positif.` };
    }
    return { ok: true, value: trimmed };
  }
  if (tableDef.primaryKey.pattern && !tableDef.primaryKey.pattern.test(trimmed)) {
    return { ok: false, message: `Format ID untuk ${tableDef.name} tidak sesuai aturan.` };
  }
  return { ok: true, value: trimmed };
}

export function validateColumnValue(
  colDef: AdminColumnDef,
  rawValue: unknown,
): { ok: true; value: unknown } | { ok: false; message: string } {
  if (rawValue === null || rawValue === undefined || rawValue === '') {
    if (colDef.nullable) {
      return { ok: true, value: null };
    }
    return { ok: false, message: `Kolom "${colDef.name}" tidak boleh kosong.` };
  }

  switch (colDef.type) {
    case 'uuid': {
      if (typeof rawValue !== 'string' || !UUID_RE.test(rawValue.trim())) {
        return { ok: false, message: `Kolom "${colDef.name}" harus berupa UUID valid.` };
      }
      return { ok: true, value: rawValue.trim().toLowerCase() };
    }
    case 'boolean': {
      if (typeof rawValue === 'boolean') return { ok: true, value: rawValue };
      if (rawValue === 'true') return { ok: true, value: true };
      if (rawValue === 'false') return { ok: true, value: false };
      return { ok: false, message: `Kolom "${colDef.name}" harus boolean (true/false).` };
    }
    case 'integer': {
      const n = typeof rawValue === 'number' ? rawValue : Number(rawValue);
      if (!Number.isInteger(n)) {
        return { ok: false, message: `Kolom "${colDef.name}" harus bilangan bulat.` };
      }
      if (colDef.min !== undefined && n < colDef.min) {
        return { ok: false, message: `Kolom "${colDef.name}" minimal ${colDef.min}.` };
      }
      if (colDef.max !== undefined && n > colDef.max) {
        return { ok: false, message: `Kolom "${colDef.name}" maksimal ${colDef.max}.` };
      }
      return { ok: true, value: n };
    }
    case 'number': {
      const n = typeof rawValue === 'number' ? rawValue : Number(rawValue);
      if (!Number.isFinite(n)) {
        return { ok: false, message: `Kolom "${colDef.name}" harus angka valid.` };
      }
      if (colDef.min !== undefined && n < colDef.min) {
        return { ok: false, message: `Kolom "${colDef.name}" minimal ${colDef.min}.` };
      }
      if (colDef.max !== undefined && n > colDef.max) {
        return { ok: false, message: `Kolom "${colDef.name}" maksimal ${colDef.max}.` };
      }
      return { ok: true, value: n };
    }
    case 'timestamptz': {
      if (typeof rawValue !== 'string') {
        return { ok: false, message: `Kolom "${colDef.name}" harus timestamp ISO valid.` };
      }
      const ms = Date.parse(rawValue.trim());
      if (!Number.isFinite(ms)) {
        return { ok: false, message: `Format tanggal/waktu "${colDef.name}" tidak valid.` };
      }
      return { ok: true, value: new Date(ms).toISOString() };
    }
    case 'enum': {
      if (typeof rawValue !== 'string' || !colDef.enumValues?.includes(rawValue)) {
        return {
          ok: false,
          message: `Kolom "${colDef.name}" harus salah satu dari: ${(colDef.enumValues ?? []).join(', ')}.`,
        };
      }
      return { ok: true, value: rawValue };
    }
    case 'text': {
      if (typeof rawValue !== 'string') {
        return { ok: false, message: `Kolom "${colDef.name}" harus teks.` };
      }
      const trimmed = rawValue.trim();
      if (!trimmed && !colDef.nullable) {
        return { ok: false, message: `Kolom "${colDef.name}" tidak boleh kosong.` };
      }
      if (!trimmed && colDef.nullable) {
        return { ok: true, value: null };
      }
      if (colDef.maxLength && trimmed.length > colDef.maxLength) {
        return {
          ok: false,
          message: `Kolom "${colDef.name}" melebihi batas ${colDef.maxLength} karakter.`,
        };
      }
      if (colDef.pattern && !colDef.pattern.test(trimmed)) {
        return { ok: false, message: `Format nilai "${colDef.name}" tidak sesuai aturan.` };
      }
      if (colDef.httpsOnly) {
        try {
          const parsed = new URL(trimmed);
          if (parsed.protocol !== 'https:') {
            return { ok: false, message: `Kolom "${colDef.name}" wajib menggunakan URL https://.` };
          }
        } catch {
          return { ok: false, message: `Kolom "${colDef.name}" bukan URL HTTPS valid.` };
        }
      }
      return { ok: true, value: trimmed };
    }
  }
}

export function maskRowForList(
  tableDef: AdminTableDef,
  row: Record<string, unknown>,
): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const colDef of tableDef.columns) {
    const val = row[colDef.name];
    if (colDef.maskedInList && typeof val === 'string') {
      out[colDef.name] = maskEmailAddress(val);
    } else if (val instanceof Date) {
      out[colDef.name] = val.toISOString();
    } else {
      out[colDef.name] = val ?? null;
    }
  }
  return out;
}

export function serializeTableDescriptor(tableDef: AdminTableDef) {
  return {
    name: tableDef.name,
    label: tableDef.label,
    description: tableDef.description,
    category: tableDef.category,
    primaryKey: tableDef.primaryKey.name,
    primaryKeyType: tableDef.primaryKey.type,
    defaultSort: {
      column: tableDef.defaultSort.column,
      direction: tableDef.defaultSort.direction,
    },
    sensitiveRead: tableDef.sensitiveRead,
    canCreate: tableDef.canCreate,
    canUpdate: tableDef.canUpdate,
    deleteMode: tableDef.deleteMode,
    softDeleteLabel: tableDef.softDeleteLabel ?? null,
    columns: tableDef.columns.map((c) => ({
      name: c.name,
      label: c.label,
      type: c.type,
      enumValues: c.enumValues ?? null,
      nullable: Boolean(c.nullable),
      maxLength: c.maxLength ?? null,
      min: c.min ?? null,
      max: c.max ?? null,
      httpsOnly: Boolean(c.httpsOnly),
      editable: c.editable,
      creatable: c.creatable,
      requiredOnCreate: Boolean(c.requiredOnCreate),
      searchable: c.searchable,
      filterable: c.filterable,
      sortable: c.sortable,
      maskedInList: Boolean(c.maskedInList),
    })),
  };
}

export interface DbCursorPayload {
  s: string;
  id: string;
}

export function encodeDbCursor(sortVal: unknown, pkVal: unknown): string | null {
  if (sortVal === null || sortVal === undefined || pkVal === null || pkVal === undefined) {
    return null;
  }
  const s = sortVal instanceof Date ? sortVal.toISOString() : String(sortVal);
  const id = String(pkVal);
  return Buffer.from(JSON.stringify({ s, id }), 'utf8').toString('base64url');
}

export function decodeDbCursor(raw: string | undefined): DbCursorPayload | null {
  if (!raw || raw.length > 512) return null;
  try {
    const parsed = JSON.parse(Buffer.from(raw, 'base64url').toString('utf8')) as Partial<DbCursorPayload>;
    if (typeof parsed.s === 'string' && typeof parsed.id === 'string' && parsed.id.length <= 160) {
      return { s: parsed.s, id: parsed.id };
    }
    return null;
  } catch {
    return null;
  }
}

export function escapeIlikePattern(raw: string): string {
  return raw.replace(/[\\%_]/g, (ch) => `\\${ch}`);
}

export function sqlParamCastForType(type: AdminColumnType | 'bigint'): string {
  switch (type) {
    case 'uuid':
      return '::uuid';
    case 'boolean':
      return '::boolean';
    case 'integer':
      return '::integer';
    case 'bigint':
      return '::bigint';
    case 'number':
      return '::double precision';
    case 'timestamptz':
      return '::timestamptz';
    default:
      return '::text';
  }
}
