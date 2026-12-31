import Oidc from '../oidc/authentication.ts'
import { sql } from 'drizzle-orm'
import { users } from '../../../db/schema.ts'

/**
 * Keep returning FAF players on their original wiki accounts across renames.
 * The built-in OIDC strategy handles sign-in and token verification. We override
 * profile() because Wiki.js 3.14 chooses a user by email in loginWithProvider()
 * (backend/models/users.ts) before recording the provider ID. Setting idClaim
 * to 'sub' alone therefore cannot recover an existing account.
 *
 * Wiki.js v2 stored <username>@faforever.com as a synthetic address. A player's
 * real email won't generally match it. Rebuilding the alias from today's name
 * could split a returning player's account or give someone who reused the name
 * access to the previous owner's account, including their permissions.
 *
 * The v2 migration linked each known account to its stable numeric FAF player
 * ID (Hydra's sub) in users.auth[strategyId].id. Preserve the wiki strategy UUID
 * when changing SSO settings. Recreating it under a new UUID hides those links
 * and makes returning players look like new registrations.
 *
 * On Wiki.js upgrades, check profileFromClaims() in backend/helpers/authClaims.ts,
 * the users.auth schema and loginWithProvider(). Test that a renamed player keeps
 * the same wiki user ID, groups and edit history, and that another player taking
 * the old name gets a separate account. The stock strategy can replace this
 * adapter once it can match the stored subject first, or once the issuer supplies
 * a stable, unique alias that matches every linked account's stored address.
 */
export default class FafAuthentication extends Oidc {
  constructor(id: string) {
    super(id, {
      clientId: 'b44e0022-f6a7-41ec-b6c1-3932b00c88aa',
      clientSecret: process.env.FAF_CLIENT_SECRET,
      issuer: process.env.FAF_ISSUER,
      scopes: 'openid public_profile',
      useDiscovery: true,
      allowInsecureHttp: false,
      idClaim: 'sub',
      // profileFromClaims() requires a nonempty string for email. Use sub as
      // a placeholder and replace it on both return paths before Wiki.js looks
      // up the account. Never pass the provider's personal email through.
      emailClaim: 'sub',
      displayNameClaim: 'preferred_username'
    })
  }
  async profile(flow: Parameters<Oidc['profile']>[0]) {
    const verified = await super.profile(flow)
    const subject = String(verified.id)
    if (!/^[1-9][0-9]{0,9}$/.test(subject) || Number(subject) > 2147483647) {
      throw new Error('ERR_LOGIN_FAILED')
    }
    // Two rows are enough to detect an ambiguous link and refuse the login.
    const matches = await WIKI.db.select().from(users).where(
      sql`${users.auth} -> ${this.strategyId}::text ->> 'id' = ${subject}`
    ).limit(2)
    if (matches.length > 1) throw new Error('ERR_LOGIN_FAILED')
    const user = matches[0]
    if (user) {
      if (!user.isActive || user.isSystem) throw new Error('ERR_LOGIN_FAILED')
      // The stored email selects the original row. Keep its wiki display name too.
      return {id: subject, email: user.email, name: user.name}
    }
    // For an unlinked subject, reserve a non-deliverable alias based on the FAF
    // ID. An existing address without a matching subject is a conflict because
    // loginWithProvider() would otherwise sign the player into that account.
    const email = 'faf-' + subject + '@users.faforever.invalid'
    if (await WIKI.models.users.getByEmail(email)) throw new Error('ERR_LOGIN_FAILED')
    return {id: subject, email, name: verified.name || 'FAF ' + subject}
  }
}
