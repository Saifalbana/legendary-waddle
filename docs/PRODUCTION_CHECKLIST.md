# LUMORA — Production checklist

## Release blockers

- [ ] Create separate Supabase staging and production projects.
- [ ] Apply migrations in staging; validate every RLS policy using anon, user A, user B, agency manager, moderator, admin, and service role.
- [ ] Review SQL policies with Supabase advisor and a security reviewer. Verify conversation creation/invites, room seat assignment, role promotion, game state writes, agency scoping, and admin role provisioning.
- [ ] Add server-side functions for atomic gift purchase, gift delivery, paid coin credit, refunds, VIP purchase, mission rewards, and game entry fees. Require idempotency keys and audit records.
- [ ] Integrate a payment provider available to the operating business; verify webhook signatures and payment state server-side. Never trust client payment success.
- [ ] Configure LiveKit secrets, deploy the token function, connect the LiveKit client, and test host/speaker/listener permissions and token expiry.
- [ ] Implement real-time chat, secure media upload, moderation, block/report flows, and push notifications.
- [ ] Implement authoritative game servers/state validation for Ludo, Domino, Dice, RPS, Slot, Match-3, Uno, and Chess. Keep free Ludo/Domino balances separate from paid coins.
- [ ] Build agency onboarding/approval, agency-scoped reports, PK teams, host activity accounting, commissions, and payout eligibility.
- [ ] Build owner/admin/moderator dashboards with least-privilege permissions and audit trails.
- [ ] Add rate limits, abuse controls, account deletion/export flows, privacy policy, terms, age controls, backups, monitoring, and incident response.
- [ ] Add automated unit/integration/e2e tests, dependency scanning, Android signing, release workflow, and real-device QA.
- [ ] Validate localization, accessibility, poor-network behavior, reconnect flows, and Android lifecycle/audio permissions.

## Secrets

Never commit .env files, Supabase service-role keys, LiveKit API secrets, payment secrets, signing keys, or webhook secrets. Use Supabase secrets and GitHub Actions secrets where appropriate.