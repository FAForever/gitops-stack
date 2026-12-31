# Wiki.js 3 deployment

The production override selects the existing 3.x database and workload. The legacy deployment stays scaled down so only one version writes to Git. Keep the 2.x Git target disabled during rollback until its branch is compatible with 2.x.

Before enabling 3.x, verify these namespace resources and the registered HTTPS callbacks for both hostnames.

* Secret `wikijs3-db` supplies `DB_PASS` for the separate `wikijs3` database.
* Secret `wikijs3-oidc` supplies the Hydra client secret under `oidc`.
* ConfigMaps `wikijs3-de` and `wikijs3-ru` supply the matching locale packs.
* The authentication module in this chart uses the production Hydra issuer and client ID. Use a separate client and issuer for a test deployment.

## Account deletion

The private listener and its caller have separate flags. Both default to off.

1. Check the [database function](deletion.sql) and its prerequisites. Production already has this schema. For a fresh install use a single transaction, seed the one settings row with the inactive replacement user's UUID and the FAF authentication strategy UUID, and populate `faf.identity` from verified numeric subjects and migrated user UUIDs. Check these against the imported authentication links before enabling requests.
2. Provision the restricted login `faf_wiki_deletion`. It only needs database connect, schema usage on `faf` and execute on `faf.delete_account(integer)`. Create Secret `wikijs3-deletion` with its password under `db` and a dedicated random bearer token under `token` of at least 40 characters.
3. Enable `wiki3.deletionEnabled` in the wiki chart. The ClusterIP endpoint accepts requests from the user service. Verify it in test with disposable accounts and check repeat delivery, administrator protection and ownership transfer.
4. Deploy a user-service release that supports `WIKIJS_USE_V3`. Set its `WIKIJS_TOKEN` to the same dedicated token and enable `wiki3DeletionEnabled` in the user-service chart. Confirm successful processing before redelivering pending wiki deletion events from the dead-letter queue.
