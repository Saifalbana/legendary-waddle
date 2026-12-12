# LUMORA — Production checklist

## Release blockers

- [ ] Create separate Supabase staging and production projects.
- [ ] Apply migrations 001–005 in order in staging; validate every RLS policy using anon, user A, user B, agency manager, moderator, admin, and service role. The migrations have not yet been applied to a live Supabase project.
- [ ] Review SQL policies with Supabase advisor and a security reviewer. Verify conversation creation/invites, room seat assignment, role promotion, game state writes, agency scoping, and admin role provisioning.
- [ ] Extend server-side transactions for paid coin credit, refunds, VIP purchase, mission rewards, game entry fees, gift inventory delivery, and payouts. The current gift-send RPC debits paid coins atomically but is not a full creator revenue/settlement system.
- [ ] Integrate a payment provider available to the operating business; verify webhook signatures and payment state server-side. Never trust client payment success.
- [ ] Configure LiveKit secrets and deploy the token function; the client connection and microphone controls are wired, but real deployment, device tests, reconnect handling, and host/speaker/listener permission tests remain.
- [ ] Enable Supabase Realtime for the messages table and test subscriptions, add secure media upload/storage policies, moderation, block/report flows, and push notifications. Direct conversation creation, text sending, history loading, and realtime subscription code are wired.
- [ ] Implement authoritative game servers/state validation and playable boards for Ludo, Domino, Dice, RPS, Slot, Match-3, Uno, and Chess. Session creation/joining is wired for Ludo/Domino only; keep free Ludo/Domino balances separate from paid coins.
- [ ] Build agency onboarding/approval, agency-scoped reports, PK teams, host activity accounting, commissions, and payout eligibility.
- [ ] Build owner/admin/moderator dashboards with least-privilege permissions and audit trails.
- [ ] Add rate limits, abuse controls, account deletion/export flows, privacy policy, terms, age controls, backups, monitoring, and incident response.
- [ ] Add automated unit/integration/e2e tests, dependency scanning, Android signing, release workflow, and real-device QA.
- [ ] Validate localization, accessibility, poor-network behavior, reconnect flows, and Android lifecycle/audio permissions.

## Secrets

Never commit .env files, Supabase service-role keys, LiveKit API secrets, payment secrets, signing keys, or webhook secrets. Use Supabase secrets and GitHub Actions secrets where appropriate.\n## Current branch implementation notes\n\n- Room create/list/join and room lifecycle RPCs are present; LiveKit token issuance and client connection code are present but require external secrets and deployment.\n- Direct one-to-one conversation creation and text sending are present; no realtime listener or media upload flow yet.\n- Gift catalog listing and paid-coin debit for gift sending are present; seed gift catalogue records and validate with concurrent transaction tests.\n- Ludo/Domino session creation and joining are present; no actual game rules/state engine, turn validation, or game-specific wallet ledger has been implemented.\n- Do not describe the app as production-ready until every release blocker above is closed and CI/device testing succeeds.\n