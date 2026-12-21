import {
  bigint,
  boolean,
  index,
  integer,
  jsonb,
  pgTable,
  primaryKey,
  serial,
  text,
  timestamp,
  uniqueIndex,
} from "drizzle-orm/pg-core";

const ts = (name: string) => timestamp(name, { withTimezone: true });

export const users = pgTable(
  "users",
  {
    id: serial("id").primaryKey(),
    // Immutable numeric public player ID (identity sequence, never updated)
    publicId: integer("public_id").generatedAlwaysAsIdentity({ startWith: 1000001 }).notNull(),
    username: text("username").notNull(),
    usernameLower: text("username_lower").notNull(),
    avatar: text("avatar").notNull().default("av_cyrus"),
    frame: text("frame").notNull().default("fr_basic"),
    cardBack: text("card_back").notNull().default("cb_classic"),
    tableSkin: text("table_skin").notNull().default("tb_classic"),
    badges: jsonb("badges").$type<string[]>().notNull().default([]),
    coins: integer("coins").notNull().default(0),
    xp: integer("xp").notNull().default(0),
    level: integer("level").notNull().default(1),
    wins: integer("wins").notNull().default(0),
    matches: integer("matches").notNull().default(0),
    role: text("role").notNull().default("player"), // player | moderator | admin
    status: text("status").notNull().default("active"), // active | suspended | banned
    restrictedUntil: ts("restricted_until"), // moderator restriction (no online play)
    statusUntil: ts("status_until"),
    leaveViolations: integer("leave_violations").notNull().default(0),
    onlineBanUntil: ts("online_ban_until"),
    freeNameChanges: integer("free_name_changes").notNull().default(0),
    lastFreeNameChangeAt: ts("last_free_name_change_at"),
    lastNameChangeAt: ts("last_name_change_at"),
    dailyStage: integer("daily_stage").notNull().default(0),
    lastDailyDate: text("last_daily_date"),
    email: text("email"),
    passwordHash: text("password_hash"),
    notifPrefs: jsonb("notif_prefs")
      .$type<Record<string, boolean>>()
      .notNull()
      .default({ friend_request: true, friend_online: true, invite: true, result: true, leaderboard: true, announcement: true }),
    lang: text("lang").notNull().default("fa"),
    activeMatchId: integer("active_match_id"),
    createdAt: ts("created_at").notNull().defaultNow(),
    lastSeenAt: ts("last_seen_at").notNull().defaultNow(),
  },
  (t) => [
    uniqueIndex("users_username_lower_uq").on(t.usernameLower),
    uniqueIndex("users_public_id_uq").on(t.publicId),
    uniqueIndex("users_email_uq").on(t.email),
    index("users_wins_idx").on(t.wins),
    index("users_coins_idx").on(t.coins),
  ]
);

export const sessions = pgTable(
  "sessions",
  {
    id: serial("id").primaryKey(),
    userId: integer("user_id").notNull(),
    tokenHash: text("token_hash").notNull(),
    createdAt: ts("created_at").notNull().defaultNow(),
    expiresAt: ts("expires_at").notNull(),
  },
  (t) => [uniqueIndex("sessions_token_uq").on(t.tokenHash), index("sessions_user_idx").on(t.userId)]
);

export const appConfig = pgTable("app_config", {
  key: text("key").primaryKey(),
  value: jsonb("value").notNull(),
  updatedAt: ts("updated_at").notNull().defaultNow(),
  updatedBy: integer("updated_by"),
});

export const coinTransactions = pgTable(
  "coin_transactions",
  {
    id: serial("id").primaryKey(),
    userId: integer("user_id").notNull(),
    delta: integer("delta").notNull(),
    balanceAfter: integer("balance_after").notNull().default(0),
    reason: text("reason").notNull(),
    ref: text("ref"),
    idempotencyKey: text("idempotency_key").notNull(),
    createdAt: ts("created_at").notNull().defaultNow(),
  },
  (t) => [
    uniqueIndex("coin_tx_idem_uq").on(t.idempotencyKey),
    index("coin_tx_user_idx").on(t.userId, t.createdAt),
  ]
);

export const xpTransactions = pgTable(
  "xp_transactions",
  {
    id: serial("id").primaryKey(),
    userId: integer("user_id").notNull(),
    delta: integer("delta").notNull(),
    reason: text("reason").notNull(),
    idempotencyKey: text("idempotency_key").notNull(),
    createdAt: ts("created_at").notNull().defaultNow(),
  },
  (t) => [uniqueIndex("xp_tx_idem_uq").on(t.idempotencyKey)]
);

export const storeItems = pgTable("store_items", {
  id: text("id").primaryKey(),
  type: text("type").notNull(), // avatar | frame | cardback | badge | table | bundle
  nameFa: text("name_fa").notNull(),
  nameEn: text("name_en").notNull(),
  price: integer("price"), // coins; null = not purchasable with coins
  bundleId: text("bundle_id"), // exclusive to this bundle when set
  premiumPrice: integer("premium_price"), // future real-money price (toman); bundles only
  rarity: text("rarity").notNull().default("common"),
  data: jsonb("data").$type<Record<string, unknown>>().notNull().default({}),
  sortOrder: integer("sort_order").notNull().default(0),
  enabled: boolean("enabled").notNull().default(true),
});

export const inventory = pgTable(
  "inventory",
  {
    userId: integer("user_id").notNull(),
    itemId: text("item_id").notNull(),
    source: text("source").notNull(),
    acquiredAt: ts("acquired_at").notNull().defaultNow(),
  },
  (t) => [primaryKey({ columns: [t.userId, t.itemId] })]
);

export const purchases = pgTable(
  "purchases",
  {
    id: serial("id").primaryKey(),
    userId: integer("user_id").notNull(),
    provider: text("provider").notNull(), // bazaar | myket | google
    productId: text("product_id").notNull(),
    receiptToken: text("receipt_token").notNull(),
    status: text("status").notNull().default("pending"),
    createdAt: ts("created_at").notNull().defaultNow(),
  },
  (t) => [uniqueIndex("purchases_receipt_uq").on(t.provider, t.receiptToken)]
);

export const friendRequests = pgTable(
  "friend_requests",
  {
    id: serial("id").primaryKey(),
    fromId: integer("from_id").notNull(),
    toId: integer("to_id").notNull(),
    status: text("status").notNull().default("pending"),
    createdAt: ts("created_at").notNull().defaultNow(),
  },
  (t) => [uniqueIndex("friend_req_pair_uq").on(t.fromId, t.toId), index("friend_req_to_idx").on(t.toId)]
);

export const friendships = pgTable(
  "friendships",
  {
    userLow: integer("user_low").notNull(),
    userHigh: integer("user_high").notNull(),
    createdAt: ts("created_at").notNull().defaultNow(),
  },
  (t) => [primaryKey({ columns: [t.userLow, t.userHigh] }), index("friendships_high_idx").on(t.userHigh)]
);

export const lobbies = pgTable("lobbies", {
  id: serial("id").primaryKey(),
  length: integer("length").notNull(),
  isPublic: boolean("is_public").notNull().default(false),
  hostId: integer("host_id").notNull(),
  status: text("status").notNull().default("open"), // open | started | closed
  searchUntil: bigint("search_until", { mode: "number" }),
  matchId: integer("match_id"),
  createdAt: ts("created_at").notNull().defaultNow(),
});

export const lobbyMembers = pgTable(
  "lobby_members",
  {
    lobbyId: integer("lobby_id").notNull(),
    userId: integer("user_id").notNull(),
    seat: integer("seat").notNull(),
    ready: boolean("ready").notNull().default(false),
    joinedAt: ts("joined_at").notNull().defaultNow(),
  },
  (t) => [
    primaryKey({ columns: [t.lobbyId, t.userId] }),
    uniqueIndex("lobby_seat_uq").on(t.lobbyId, t.seat), // seat locking
    uniqueIndex("lobby_one_per_user_uq").on(t.userId), // one lobby at a time
  ]
);

export const matches = pgTable(
  "matches",
  {
    id: serial("id").primaryKey(),
    length: integer("length").notNull(),
    entryFee: integer("entry_fee").notNull(),
    status: text("status").notNull().default("running"), // running | finished | cancelled
    state: jsonb("state").notNull(), // authoritative state (server only)
    nextWake: bigint("next_wake", { mode: "number" }).notNull().default(0),
    beats: jsonb("beats").$type<Record<string, { seen: number; beat: number; stable: number }>>().notNull().default({}),
    settled: boolean("settled").notNull().default(false),
    result: jsonb("result"),
    startedAt: ts("started_at").notNull().defaultNow(),
    finishedAt: ts("finished_at"),
  },
  (t) => [index("matches_status_wake_idx").on(t.status, t.nextWake)]
);

export const matchPlayers = pgTable(
  "match_players",
  {
    matchId: integer("match_id").notNull(),
    seat: integer("seat").notNull(),
    userId: integer("user_id"),
    isBot: boolean("is_bot").notNull().default(false),
    won: boolean("won").notNull().default(false),
    coinsDelta: integer("coins_delta").notNull().default(0),
    xpGained: integer("xp_gained").notNull().default(0),
    leftVoluntarily: boolean("left_voluntarily").notNull().default(false),
    finishedAt: ts("finished_at"),
  },
  (t) => [
    primaryKey({ columns: [t.matchId, t.seat] }),
    index("match_players_user_idx").on(t.userId, t.finishedAt),
    index("match_players_finished_idx").on(t.finishedAt),
  ]
);

export const gameEvents = pgTable(
  "game_events",
  {
    id: serial("id").primaryKey(),
    matchId: integer("match_id").notNull(),
    seq: integer("seq").notNull(),
    type: text("type").notNull(),
    data: jsonb("data").notNull(),
    at: ts("at").notNull().defaultNow(),
  },
  (t) => [index("game_events_match_idx").on(t.matchId, t.seq)]
);

export const reports = pgTable(
  "reports",
  {
    id: serial("id").primaryKey(),
    reporterId: integer("reporter_id").notNull(),
    targetId: integer("target_id").notNull(),
    category: text("category").notNull(),
    note: text("note"),
    matchId: integer("match_id"),
    status: text("status").notNull().default("open"), // open | actioned | dismissed
    reviewedBy: integer("reviewed_by"),
    reviewedAt: ts("reviewed_at"),
    createdAt: ts("created_at").notNull().defaultNow(),
  },
  (t) => [index("reports_status_idx").on(t.status, t.createdAt), index("reports_target_idx").on(t.targetId)]
);

export const moderationActions = pgTable("moderation_actions", {
  id: serial("id").primaryKey(),
  targetId: integer("target_id").notNull(),
  moderatorId: integer("moderator_id").notNull(),
  action: text("action").notNull(), // warning | restriction | suspension | ban | unban
  reason: text("reason"),
  expiresAt: ts("expires_at"),
  reportId: integer("report_id"),
  createdAt: ts("created_at").notNull().defaultNow(),
});

export const auditLog = pgTable("audit_log", {
  id: serial("id").primaryKey(),
  actorId: integer("actor_id"),
  action: text("action").notNull(),
  target: text("target"),
  detail: jsonb("detail"),
  at: ts("at").notNull().defaultNow(),
});

export const notifications = pgTable(
  "notifications",
  {
    id: serial("id").primaryKey(),
    userId: integer("user_id").notNull(),
    category: text("category").notNull(),
    data: jsonb("data").$type<Record<string, unknown>>().notNull().default({}),
    readAt: ts("read_at"),
    createdAt: ts("created_at").notNull().defaultNow(),
  },
  (t) => [index("notif_user_idx").on(t.userId, t.createdAt)]
);

export const announcements = pgTable("announcements", {
  id: serial("id").primaryKey(),
  titleFa: text("title_fa").notNull(),
  titleEn: text("title_en").notNull(),
  bodyFa: text("body_fa").notNull(),
  bodyEn: text("body_en").notNull(),
  active: boolean("active").notNull().default(true),
  createdAt: ts("created_at").notNull().defaultNow(),
});

export const dailyClaims = pgTable(
  "daily_claims",
  {
    id: serial("id").primaryKey(),
    userId: integer("user_id").notNull(),
    dateKey: text("date_key").notNull(),
    stage: integer("stage").notNull(),
    coins: integer("coins").notNull(),
    itemId: text("item_id"),
    createdAt: ts("created_at").notNull().defaultNow(),
  },
  (t) => [uniqueIndex("daily_claim_uq").on(t.userId, t.dateKey)]
);

export const adSessions = pgTable(
  "ad_sessions",
  {
    nonce: text("nonce").primaryKey(),
    userId: integer("user_id").notNull(),
    placement: text("placement").notNull(),
    status: text("status").notNull().default("started"), // started | credited | rejected
    coins: integer("coins").notNull().default(0),
    startedAt: ts("started_at").notNull().defaultNow(),
    creditedAt: ts("credited_at"),
  },
  (t) => [index("ad_sessions_user_idx").on(t.userId, t.startedAt)]
);

export const leaderboardRewards = pgTable(
  "leaderboard_rewards",
  {
    id: serial("id").primaryKey(),
    periodKey: text("period_key").notNull(),
    category: text("category").notNull(),
    rank: integer("rank").notNull(),
    userId: integer("user_id").notNull(),
    coins: integer("coins").notNull().default(0),
    itemId: text("item_id"),
    createdAt: ts("created_at").notNull().defaultNow(),
  },
  (t) => [uniqueIndex("lb_reward_uq").on(t.periodKey, t.category, t.rank)]
);

export const offlineFees = pgTable(
  "offline_fees",
  {
    id: text("id").primaryKey(), // client-generated idempotency id
    userId: integer("user_id").notNull(),
    coins: integer("coins").notNull(),
    createdAt: ts("created_at").notNull().defaultNow(),
  },
  (t) => [index("offline_fees_user_idx").on(t.userId)]
);
