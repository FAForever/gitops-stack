import { readFileSync } from 'node:fs'
import Oidc from '../oidc/authentication.ts'
import { sql } from 'drizzle-orm'
import { users } from '../../../db/schema.ts'

// The original Wiki.js strategy used username-based aliases. Only the original
// Hydra subject may claim an imported alias, even after a username change.
export default class FafAuthentication extends Oidc {
  constructor(id: string, config: Record<string, unknown>) {
    super(id, {
      clientId: 'b396511c-0303-4d43-8308-57fdb06eeec0',
      clientSecret: readFileSync('/etc/faf/oidc','utf8').trim(),
      issuer: 'https://hydra.faforever.com',
      scopes: 'openid public_profile',
      useDiscovery: true,
      allowInsecureHttp: false,
      idClaim: 'sub',
      // Use the verified OIDC subject as the intermediate value. No email
      // address or username from the provider is ever used to select a user.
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
    const matches = await WIKI.db.select().from(users).where(
      sql`${users.auth} -> ${this.strategyId}::text ->> 'id' = ${subject}`
    ).limit(2)
    if (matches.length > 1) throw new Error('ERR_LOGIN_FAILED')
    const user = matches[0]
    if (user) {
      if (!user.isActive || user.isSystem) throw new Error('ERR_LOGIN_FAILED')
      return {id: subject, email: user.email, name: user.name}
    }
    // A brand new subject gets a reserved alias. Never attach it to any existing address.
    const email = 'faf-' + subject + '@users.faforever.invalid'
    if (await WIKI.models.users.getByEmail(email)) throw new Error('ERR_LOGIN_FAILED')
    return {id: subject, email, name: verified.name || 'FAF ' + subject}
  }
}
