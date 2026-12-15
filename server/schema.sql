PRAGMA foreign_keys=ON;
CREATE TABLE IF NOT EXISTS users(id TEXT PRIMARY KEY,email TEXT UNIQUE NOT NULL,password TEXT NOT NULL,name TEXT NOT NULL,producer INTEGER DEFAULT 0,approved INTEGER DEFAULT 0,admin INTEGER DEFAULT 0,disabled INTEGER DEFAULT 0,location TEXT NOT NULL DEFAULT '',profile_image TEXT NOT NULL DEFAULT '',created INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS sessions(token TEXT PRIMARY KEY,user_id TEXT NOT NULL REFERENCES users(id),expires INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS beats(id TEXT PRIMARY KEY,owner TEXT NOT NULL REFERENCES users(id),title TEXT NOT NULL,description TEXT DEFAULT '',genre TEXT NOT NULL,bpm INTEGER NOT NULL,musical_key TEXT NOT NULL,price INTEGER NOT NULL CHECK(price>0),status TEXT NOT NULL DEFAULT 'draft',master TEXT,preview TEXT,artwork TEXT,checksum TEXT,rights INTEGER DEFAULT 0,disclosures TEXT DEFAULT '',created INTEGER NOT NULL,error TEXT DEFAULT '');
CREATE TABLE IF NOT EXISTS favourites(user_id TEXT REFERENCES users(id),beat_id TEXT REFERENCES beats(id),PRIMARY KEY(user_id,beat_id));
CREATE TABLE IF NOT EXISTS orders(id TEXT PRIMARY KEY,buyer TEXT NOT NULL REFERENCES users(id),beat_id TEXT NOT NULL REFERENCES beats(id),producer TEXT NOT NULL REFERENCES users(id),amount INTEGER NOT NULL,currency TEXT NOT NULL DEFAULT 'GHS',commission_bps INTEGER NOT NULL,status TEXT NOT NULL,provider TEXT NOT NULL,provider_id TEXT UNIQUE,checkout_url TEXT,licence TEXT NOT NULL,checksum TEXT NOT NULL,created INTEGER NOT NULL,paid INTEGER,hold_until INTEGER NOT NULL DEFAULT 0,delivery_status TEXT NOT NULL DEFAULT 'pending',delivery_attempts INTEGER NOT NULL DEFAULT 0,delivery_error TEXT NOT NULL DEFAULT '',delivered_at INTEGER,delivery_updated INTEGER NOT NULL DEFAULT 0);
CREATE UNIQUE INDEX IF NOT EXISTS exclusive_active ON orders(beat_id) WHERE status IN ('initializing','pending','paid','refund_review','reversed');
CREATE TABLE IF NOT EXISTS ledger(id TEXT PRIMARY KEY,order_id TEXT REFERENCES orders(id),user_id TEXT REFERENCES users(id),account TEXT NOT NULL,amount INTEGER NOT NULL,created INTEGER NOT NULL,UNIQUE(order_id,account));
CREATE TABLE IF NOT EXISTS payouts(id TEXT PRIMARY KEY,user_id TEXT REFERENCES users(id),amount INTEGER NOT NULL CHECK(amount>0),details TEXT NOT NULL,status TEXT DEFAULT 'requested',reference TEXT DEFAULT '',created INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS reports(id TEXT PRIMARY KEY,user_id TEXT REFERENCES users(id),beat_id TEXT REFERENCES beats(id),reason TEXT NOT NULL,status TEXT DEFAULT 'open',created INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS audit(id TEXT PRIMARY KEY,actor TEXT,action TEXT NOT NULL,target TEXT NOT NULL,detail TEXT NOT NULL,created INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS webhook_events(id TEXT PRIMARY KEY,payload TEXT NOT NULL,status TEXT NOT NULL,created INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS reset_tokens(token TEXT PRIMARY KEY,user_id TEXT REFERENCES users(id),expires INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS notification_settings(
    id INTEGER PRIMARY KEY CHECK(id=1),
    enabled INTEGER NOT NULL DEFAULT 1,
    title TEXT NOT NULL DEFAULT 'Welcome to GrinoBeats',
    message TEXT NOT NULL DEFAULT 'Are you looking for beats to buy, or do you produce beats to sell?',
    producer_guide TEXT NOT NULL DEFAULT 'Create a producer account to upload original beats, submit them for review and receive earnings from sales.',
    frequency TEXT NOT NULL DEFAULT 'once',
    updated INTEGER NOT NULL DEFAULT 0
);
INSERT OR IGNORE INTO notification_settings(id,enabled,title,message,producer_guide,frequency,updated)
VALUES(1,1,'Welcome to GrinoBeats','Are you looking for beats to buy, or do you produce beats to sell?','Create a producer account to upload original beats, submit them for review and receive earnings from sales.','once',0);
CREATE INDEX IF NOT EXISTS beat_search ON beats(status,genre,bpm);
CREATE INDEX IF NOT EXISTS buyer_orders ON orders(buyer,created);
PRAGMA user_version=1;
