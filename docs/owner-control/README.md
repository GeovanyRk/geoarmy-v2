# OWNER CONTROL — candidate, NOT deployed

All scope approved by owner; no further approval of functional design required. The branch is intentionally isolated from both main branches and the shared production database. Files in this folder are review candidates, not applied migrations.

## Included
1. phase-1-review.sql: immutable profile-based singleton authority (keep admin), self-only RPC, XP/GCOIN/VIP leaderboard exclusion before row numbering.
2. phase-2-review.sql: idempotent audited XP through existing XP engine, protected separate streak counter (no fabricated historical check-ins), Plus access.
3. phase-3-review.sql: Christmas ranking denominator, Santa tree reward guard, Awards fixed/external candidate exclusions, no owner Plus claim or pinata real prize, winner final guard. Existing admin exclusions preserved; owner jury vote preserved.
4. phase-4-wallet-review.sql and owner-wallet-edge.ts: service-only wallet adjustment, existing ledger, verified user JWT, actor never provided by browser, idempotency. Existing debt/reserved/precision checks remain.
5. js/geoarmy-owner-control.js mounted in Mi Geo Army. Fail closed; wallet feature flag off until verified deployment.

## Mandatory predeployment
- Work on isolated local/staging DB. No separate Supabase dev branch was found. Never run review SQL in live DB just to test. Seed owner fixture matching migration preconditions, plus non-owner admin/member. Review current live function definitions for drift and preserve ACL/ownership. Apply all four phases together; phase 2 alone could open automatic Plus reward paths. Use a single reviewed transaction/migration for deployment after tests, not four independent commits. Confirm no public access to private schema data; check DB advisors. 
- Verify owner-only authorization (anonymous, member, mod, second admin, forged request and account switch), duplicate/replayed or concurrent request, XP ledger invariants and other profiles unchanged, streak gap/recovery/real check-ins and no member reward, no ranking gaps, Plus access and denial of real claims. Verify wallet delta for each active supported currency, decimal/reservation/debt/negative balance guards, idempotent retries, and no secrets in browser. Confirm Edge server environment and CORS; set wallet flag only after successful end-to-end tests.
- Test Christmas list selection, tree reward denial, Awards fixed/external/web and jury, and winner selection before drawing. A final guard alone is not sufficient: avoid consuming any prize slots or causing retries.
- Outstanding integration: points ledger and frontend (not Twitch channel points), owner test/simulation mode without real rewards, all mission completion paths, pass access and pass rewards, shop access and physical/paid fulfillment, birthday/onboarding, event/game penalties, bot/VPS (IRC and Discord), expeditions, activity/other rankings and upcoming feature eligibility. Discover all writers and eligibility paths, integrate the central owner predicate; never bypass actual prize/fulfillment or provider restrictions. No universal exclusion claim until coverage is tested.
- Add a tested rollback migration preserving prior definitions and audit; do not silently delete history. Validate existing users and December launch before any release.

## Verification in this chat
Read-only inspection of shared DB, confirmed matching owner identity and relevant existing functions/views; all seven candidate code/SQL/page files re-fetched from branch; browser JS parses successfully. SQL and TypeScript execution, browser integration, and VPS tests have NOT run. No main merge or production change.
