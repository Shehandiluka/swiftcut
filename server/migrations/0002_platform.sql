-- Version 2: accounts, versions, browsing, ratings, favourites, copyright claims, moderation. Adds to 0001; nothing is dropped.
ALTER TABLE creators ADD COLUMN user_id TEXT;
ALTER TABLE creators ADD COLUMN about TEXT NOT NULL DEFAULT '';
CREATE UNIQUE INDEX creators_user ON creators(user_id) WHERE user_id IS NOT NULL;

ALTER TABLE templates ADD COLUMN status TEXT NOT NULL DEFAULT 'code_only' CHECK (status IN ('code_only', 'in_review', 'listed', 'rejected'));
ALTER TABLE templates ADD COLUMN version INTEGER NOT NULL DEFAULT 1;
ALTER TABLE templates ADD COLUMN updated INTEGER NOT NULL DEFAULT 0;
ALTER TABLE templates ADD COLUMN listed INTEGER;
ALTER TABLE templates ADD COLUMN about TEXT NOT NULL DEFAULT '';
ALTER TABLE templates ADD COLUMN categories TEXT NOT NULL DEFAULT '';
ALTER TABLE templates ADD COLUMN premium INTEGER NOT NULL DEFAULT 0;
ALTER TABLE templates ADD COLUMN featured INTEGER NOT NULL DEFAULT 0;
ALTER TABLE templates ADD COLUMN reviewed INTEGER NOT NULL DEFAULT 0;
ALTER TABLE templates ADD COLUMN uses INTEGER NOT NULL DEFAULT 0;
ALTER TABLE templates ADD COLUMN stars INTEGER NOT NULL DEFAULT 0;
ALTER TABLE templates ADD COLUMN ratings INTEGER NOT NULL DEFAULT 0;
ALTER TABLE templates ADD COLUMN favourites INTEGER NOT NULL DEFAULT 0;
CREATE INDEX templates_new ON templates(status, hidden, listed);

CREATE TABLE template_versions (code TEXT NOT NULL REFERENCES templates(code) ON DELETE CASCADE, version INTEGER NOT NULL, body TEXT NOT NULL, created INTEGER NOT NULL, PRIMARY KEY (code, version));
CREATE TABLE template_uses (code TEXT NOT NULL REFERENCES templates(code) ON DELETE CASCADE, day INTEGER NOT NULL, n INTEGER NOT NULL, PRIMARY KEY (code, day));
CREATE TABLE template_ratings (code TEXT NOT NULL REFERENCES templates(code) ON DELETE CASCADE, actor TEXT NOT NULL, stars INTEGER NOT NULL CHECK (stars BETWEEN 1 AND 5), created INTEGER NOT NULL, PRIMARY KEY (code, actor));
CREATE TABLE template_favourites (code TEXT NOT NULL REFERENCES templates(code) ON DELETE CASCADE, actor TEXT NOT NULL, created INTEGER NOT NULL, PRIMARY KEY (code, actor));
CREATE INDEX ratings_actor ON template_ratings(actor);
CREATE INDEX favourites_actor ON template_favourites(actor);

CREATE TABLE claims (id TEXT PRIMARY KEY, code TEXT NOT NULL, name TEXT NOT NULL, email TEXT NOT NULL, work TEXT NOT NULL, statement TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'upheld', 'refused')), note TEXT NOT NULL DEFAULT '', created INTEGER NOT NULL);
CREATE INDEX claims_open ON claims(status, created);
CREATE TABLE moderation (id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER NOT NULL, action TEXT NOT NULL, target TEXT NOT NULL, note TEXT NOT NULL DEFAULT '');
CREATE TABLE music_blocks (id TEXT PRIMARY KEY, reason TEXT NOT NULL, created INTEGER NOT NULL);
