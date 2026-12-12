# LUMORA — Production checklist

## Release blockers

- [ ] Create separate Supabase staging and production projects; configure project URLs and public anon keys for each environment.
- [ ] Apply migrations 001–015 in numeric order in staging, including the gift repair, social graph, Ludo, Domino, reports/agencies/admin migrations. Record the applied versions and validate rollback/recovery procedures.
- [ ] Run PostgreSQL integration tests against a real Supabase-compatible database. Contract tests and successful web/APK builds do not prove that SQL migrations, RLS policies, RPCs, or realtime behavior work at runtime.
- [ ] Validate every RLS policy and RPC using anon, user A, user B, room host, room member, agency manager, moderator, admin, owner, and service role. Test cross-user and cross-agency access explicitly.
- [ ] Review SQL functions for SECURITY DEFINER safety, fixed search_path, authorization checks, transaction boundaries, race conditions, idempotency, and least privilege. Migration 013 now rejects conflicting retries for PK scores, XP awards, membership grants, payment orders, and payment settlement identifiers; this remains static-reviewed until PostgreSQL integration tests run. Obtain an independent security review before production.
- [ ] Complete Ludo rules validation: legal moves, safe squares, captures, home-lane entry, exact finish, extra turns, blocked/no-legal-move handling, player seat order, and concurrent requests. Add multiplayer state refresh/realtime and board UI tests.
- [x] Add migration 014 to reject Domino draws while the opening board is empty, where any tile is a legal play.
- [ ] Complete Domino rules validation: turn ownership, legal placement on either end, doubles, draw/pass rules, blocked games, scoring/winner selection, private-hand isolation, and concurrent play. Add multiplayer state refresh/realtime and UI tests.
- [x] Add server-only payment order and paid-coin settlement primitives using the existing wallet ledger.
- [ ] Extend server-side ledger transactions for refunds, mission rewards, game entry fees, inventory delivery, creator earnings, commissions, and payouts. Keep paid_coins, ludo_coins, and domino_coins isolated with separate auditable transaction types.
- [ ] Integrate a payment provider available to the operating business; verify webhook signatures and payment state server-side, use idempotency keys, and implement refunds/disputes. Never trust client payment success.
- [ ] Configure LiveKit secrets and deploy the token function. Test host/moderator/speaker/listener grants, microphone permissions, reconnects, network loss, Android lifecycle, and real devices.
- [x] Add migration 012 for avatar and private conversation-media buckets with owner/member-scoped Storage policies; client helpers validate MIME type and file size and generate short-lived signed URLs for private media.
- [ ] Apply and test migration 012 in Supabase staging; add malware/content moderation, retention, deletion flows, and real-device upload tests.
- [ ] Verify Supabase Realtime publication and subscriptions for private messages, rooms, game state, and relevant notifications; enforce authorization on every channel.
- [ ] Complete profiles, follow/friend/block controls, privacy settings, account deletion/export, and secure media handling.
- [x] Add PK battle schema and authenticated 4v4/8v8 create/join/start RPCs; expose create/join/start controls in the client. Score ingestion is service-role only.
- [x] Add service-role-only PK result settlement from server-recorded scores with row locking and retry-safe settled-state return.
- [ ] Implement trusted PK score ingestion, reward distribution, anti-cheat, moderation and full multiplayer tests. Settlement is only as trustworthy as the backend score source.
- [ ] Implement remaining game engines and client experiences (Dice, Rock-Paper-Scissors, Slot, Match-3, and any additional games confirmed in the product scope). Do not mark a game complete based on a menu item or placeholder.
- [ ] Complete gift inventory/backpack, animated gift assets, gift history, creator earnings, and settlement/reconciliation.
- [x] Add server-only XP award/idempotency ledger, level calculation, VIP/SVIP membership grant RPC and server-only payment order/settlement primitives.
- [ ] Connect a real payment provider with signed webhook verification, then build VIP/SVIP purchase UX, badges, frames, achievements, leaderboards, missions, events and abuse prevention.
- [ ] Build agency-scoped host management, activity/hour accounting, daily/weekly/monthly reports, goals, commissions, reward eligibility, and payout controls.
- [ ] Complete owner/admin/moderator dashboards with least-privilege staff provisioning, bans/appeals, pricing/catalog controls, wallet adjustments with audit, announcements, analytics, and immutable audit trails.
- [ ] Add rate limits, abuse controls, privacy policy, terms, age controls, backups, monitoring, alerting, and incident response.
- [ ] Add automated unit/integration/e2e tests, dependency and secret scanning, Android signing, a release workflow, and real-device QA.
- [ ] Validate Arabic localization, accessibility, poor-network behavior, reconnect flows, and Android audio/storage/notification permissions.

## Verified CI artifact

- [x] GitHub Actions run `49015531545` on `feature/lumora-platform-foundation` completed successfully: web contract tests, web build, Capacitor Android sync, Android debug APK build, and artifact upload.
- [x] Artifact `LUMORA-APK` was downloaded and its ZIP contents and SHA-256 digest were verified. This is a debug APK, not a signed production release.
- [ ] Install and test the debug APK on physical Android devices; validate login, permissions, navigation, chat, room flows, and game interactions.

## External configuration and secrets

Never commit `.env` files, Supabase service-role keys, LiveKit API secrets, payment secrets, Android signing keys, or webhook secrets. Use Supabase secrets and GitHub Actions secrets where appropriate. The LiveKit token function, payment webhooks, and production app configuration are not deployed merely because their source code exists.

## Current implementation boundaries

- Database migrations 001–017 and client code are present on the development branch; they have not been applied to a live Supabase project or validated with real PostgreSQL integration tests.
- Room creation/list/join, LiveKit token issuance source, and client microphone controls are present; real LiveKit deployment, secrets, device tests, and permission verification remain.
- Direct conversation creation, text sending, history loading, and client realtime subscription code are present; storage/media upload, notifications, and production realtime authorization still need validation.
- Gift catalogue and atomic paid-coin gift debit are present; complete creator revenue, settlement, refunds, inventory delivery, and concurrent transaction tests remain.
- Ludo and Domino have initial server-side game logic and client panels; comprehensive rule coverage, multiplayer synchronization, runtime integration tests, and UI/device QA remain.
- Reports and agency application/review workflows are present; full agency-scoped operations, host accounting, commissions, and payout eligibility remain.
- No production payment provider, production LiveKit deployment, signed release APK, independent security review, or production Supabase deployment is confirmed.
- Do not describe the app as production-ready until every release blocker above is closed and CI, database, security, and device testing succeeds.


## Migration 013 scope and verification boundary

- [x] Add PK battle/member tables with 4v4/8v8 teams and creator-controlled start after both teams fill.
- [x] Add private server-authoritative PK score event recording with idempotency key.
- [x] Add progression event ledger and service-role-only XP/level award RPC.
- [x] Add VIP/SVIP membership grant RPC restricted to service role.
- [x] Add payment order records and service-role-only paid-coin settlement through wallet ledger.
- [ ] Apply migration 013 to Supabase staging and run PostgreSQL/RLS integration tests, including duplicate and conflicting idempotency-key races.
- [ ] Integrate and verify a real payment provider webhook signature in a deployed trusted Edge Function; migration primitives alone do not process payments.
- [ ] Add PK score source authentication, match settlement and anti-cheat before production use.


## Migration 016 — staff wallet controls

- [x] Add staff-only RPC to grant or deduct paid, Ludo, and Domino coins for any user/host account.
- [x] Route adjustments through the existing wallet ledger with balance checks and idempotency.
- [x] Require an adjustment reason and write an audit-log record containing actor, target, wallet, amount, and resulting balance.
- [x] Add the administration panel and client RPC handler.
- [ ] Apply migration 016 to Supabase staging and test owner/admin authorization, non-staff denial, all wallet kinds, insufficient-balance rejection, and duplicate/conflicting idempotency keys.
- [x] Add account search by username/display name in a staff-only RPC (maximum 20 matches); verify it against Supabase staging before production.

- [x] Add staff-only paginated-by-limit account lookup (maximum 20 matches) by username/display name for selecting wallet adjustment targets.
- [ ] Apply migration 017 to Supabase staging and verify staff-only search and privacy of results.


## Hosted integration status (2026-12-13)

- [x] Add a manual-only deployment workflow for the LiveKit token Edge Function; it requires explicit GitHub Actions secrets and does not deploy on push.
- [ ] Configure the required GitHub Actions secrets and deploy to a dedicated Supabase staging project.
- [ ] Verify the deployed function with authenticated room-member and non-member test accounts.
- [ ] Apply migrations 001–020 to hosted staging only after reviewing remote migration history and taking a backup; run hosted RLS/RPC/Storage tests.
- [ ] Confirm LiveKit Cloud room creation, token grants, audio publish/subscribe, reconnect, and Android microphone lifecycle on real devices.
- [ ] Configure the production web origin and build-time Supabase URL/publishable key in the selected hosting provider.
- [ ] Select a payment processor that onboards the legal business country and bank account; complete KYC and sandbox/live webhook verification before enabling paid coins.
