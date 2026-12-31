-- Reference for a fresh database only. Already installed on the migrated production database.
-- Run in a single transaction as the Wiki.js database owner.
-- Install as a non-superuser migration owner with access to the wiki tables.
-- The HTTP service role gets schema usage and EXECUTE on this function only.
CREATE SCHEMA faf;
REVOKE ALL ON SCHEMA faf FROM PUBLIC;
CREATE TABLE faf.identity (
  subject integer PRIMARY KEY CHECK (subject>0),
  uid uuid UNIQUE NOT NULL REFERENCES wiki.users(id) ON DELETE CASCADE
);
CREATE TABLE faf.settings (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  replacement uuid NOT NULL REFERENCES wiki.users(id),
  strategy uuid NOT NULL REFERENCES wiki.authentication(id)
);
CREATE FUNCTION faf.delete_account(faf_id integer) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  target_id uuid;
  replacement_id uuid;
  provider text;
  last_link text;
  mapped integer;
BEGIN
  IF faf_id IS NULL OR faf_id<1 THEN RAISE EXCEPTION 'invalid id'; END IF;
  SELECT s.replacement,s.strategy::text INTO STRICT replacement_id,provider
  FROM faf.settings s JOIN wiki.users u ON u.id=s.replacement
  JOIN wiki.authentication a ON a.id=s.strategy
  WHERE NOT u."isActive" AND NOT u."isSystem" AND a.module='faf-hydra' FOR SHARE OF s,u,a;

  -- Include accounts created after the migration, even if they have no legacy mapping.
  -- Multiple matches or a conflict with the original subject fail the transaction.
  BEGIN
    SELECT u.id,u.auth->provider->>'id',f.subject INTO STRICT target_id,last_link,mapped
    FROM wiki.users u LEFT JOIN faf.identity f ON f.uid=u.id
    WHERE f.subject=faf_id OR u.auth->provider->>'id'=faf_id::text
    FOR UPDATE OF u;
  EXCEPTION WHEN no_data_found THEN RETURN 'absent';
  END;
  IF last_link IS DISTINCT FROM faf_id::text AND last_link IS NOT NULL
    OR mapped IS DISTINCT FROM faf_id AND mapped IS NOT NULL
    OR target_id=replacement_id
    OR EXISTS (SELECT FROM wiki.users WHERE id=target_id AND "isSystem")
    OR EXISTS (SELECT FROM wiki."userGroups" ug JOIN wiki.groups g ON g.id=ug."groupId"
       WHERE ug."userId"=target_id AND g.permissions ? 'manage:system')
    THEN RAISE EXCEPTION 'account requires manual review'; END IF;

  UPDATE wiki.pages SET "authorId"=replacement_id WHERE "authorId"=target_id;
  UPDATE wiki.pages SET "creatorId"=replacement_id WHERE "creatorId"=target_id;
  UPDATE wiki.assets SET "authorId"=replacement_id WHERE "authorId"=target_id;
  UPDATE wiki."pageEditSubmissions" SET "authorId"=replacement_id WHERE "authorId"=target_id;
  UPDATE wiki.comments SET "authorId"=replacement_id WHERE "authorId"=target_id;
  UPDATE wiki."pageHistory" SET "authorId"=replacement_id WHERE "authorId"=target_id;
  DELETE FROM wiki."userKeys" WHERE "userId"=target_id;
  DELETE FROM wiki.sessions WHERE "userId"=target_id;
  DELETE FROM wiki.users WHERE id=target_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'account changed'; END IF;
  RETURN 'deleted';
END
$$;
REVOKE ALL ON FUNCTION faf.delete_account(integer) FROM PUBLIC;
