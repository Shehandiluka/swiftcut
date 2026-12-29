-- Undoes 0002_platform.sql. Ratings, favourites, versions, claims and moderation history are lost; templates and creators stay.
DROP TABLE music_blocks; DROP TABLE moderation; DROP TABLE claims; DROP TABLE template_favourites; DROP TABLE template_ratings; DROP TABLE template_uses; DROP TABLE template_versions;
DROP INDEX templates_new; DROP INDEX creators_user;
ALTER TABLE templates DROP COLUMN favourites; ALTER TABLE templates DROP COLUMN ratings; ALTER TABLE templates DROP COLUMN stars; ALTER TABLE templates DROP COLUMN uses; ALTER TABLE templates DROP COLUMN reviewed; ALTER TABLE templates DROP COLUMN featured; ALTER TABLE templates DROP COLUMN premium;
ALTER TABLE templates DROP COLUMN categories; ALTER TABLE templates DROP COLUMN about; ALTER TABLE templates DROP COLUMN listed; ALTER TABLE templates DROP COLUMN updated; ALTER TABLE templates DROP COLUMN version; ALTER TABLE templates DROP COLUMN status;
ALTER TABLE creators DROP COLUMN about; ALTER TABLE creators DROP COLUMN user_id;
