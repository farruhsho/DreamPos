# Spec: Platform owner and super admins (D-027)

Status: implemented in the client and the rules (2026-11-30): rules, PlatformApi, console UI
(lib/features/platform), widget tests and screenshots
(test/features/platform/platform_ux_screens_test.dart); rules deployed to `dreampos-37b53` on
2026-11-30 after the review fixes (anonymous read of `platform/config` answers 403). Owner request: a screen to register the **platform
owner** (Dream Dev), who creates **super admins**; they manage all cloud users and all markets
(stores) on the platform.

## Roles (cloud only; separate from shop roles owner/admin/cashier in `users`)
| Role | Who | Can |
|---|---|---|
| `platform_owner` | exactly one account, claimed once with a one-time code | everything below + appoint/revoke super admins |
| `super_admin` | appointed by the platform owner | see/manage all stores and cloud users; cannot touch other admins |
| store member | a shop's cloud account (today's model) | only its stores |

## Bootstrap (claiming the platform)
- `platform/config` document. Created **once** by the claimant with fields `ownerUid ==
  request.auth.uid`, `ownerEmail`, `claimedAt`, `code`. The Firestore rule requires
  `hashing.sha256(request.resource.data.code).toHexString() == '<OWNER_CODE_SHA256>'`
  and that the document does not exist yet. After that it is immutable.
- The plaintext code is never in the repo; only its SHA-256 is in the rules. The owner receives it
  once from the developer. (Rules are compiled server side; a high-entropy 25-char code makes the
  hash safe to publish.)
- Current hash: `26128b4b3b5dd1a276e5d18345be923dab690f1420fc75dc242f6867ff23e0fd` (new owner code made by the owner on 2026-12-03; the code of 2026-11-30 was
  lost before the platform was claimed and is no longer accepted).

## Data (Firestore)
- `platform/config` — above.
- `platformAdmins/{uid}`: role `super_admin`, email, name, createdAt, createdBy, `active` bool.
  Written only by the platform owner (create/update; never delete — deactivate instead, with a
  required `deactivatedReason`). Appointing / reactivating needs a profile that is not blocked and
  has `emailVerified == true`; the record's e-mail is the profile's.
- `profiles/{uid}`: email, displayName, createdAt, lastSeenAt, `blocked` bool, blockedReason,
  blockedBy, `emailVerified`. Each account writes its own profile on sign-in/sign-up and once per
  session before it syncs (email and `emailVerified` from the token; cannot set `blocked`).
  Platform admins may update `blocked*` only; the owner and active super admins can only be
  unblocked.
- `stores/{store}`: existing fields + `blocked` bool, `blockedReason`, `plan` (free text for now),
  `notes`. Only platform admins may change these admin fields; store members keep their rights.
- Platform admins can read every store, its members, devices and the change log metadata (count/last
  seq), add/remove members (by uid, found through `profiles` by e-mail), create a store for a
  client (owner member = the client's uid), and block/unblock stores and accounts.

## Enforcement in rules
- `isPlatformOwner()`: `get(/platform/config).data.ownerUid == request.auth.uid`.
- `isSuperAdmin()`: `exists(platformAdmins/uid) && get(...).data.active == true`.
- `isPlatformAdmin() = isPlatformOwner() || isSuperAdmin()`.
- A **blocked account** (profiles/{uid}.blocked) or a **blocked store** cannot push, pull,
  register devices or create stores (members' rules add `!blocked`). An account **without a
  profile** cannot either (`accountActive()`), so a client that never writes it cannot dodge a
  block. Platform admins are never blocked by these checks (a blocked account is never appointed
  or reactivated; staff cannot be blocked).
- Any change of a store's `blocked*` fields carries a valid reason, the caller and the request
  time; a member removal changes only the removal fields and the role stays `owner`/`admin`.
- Nothing is ever deleted (as before). Cost: each extra `get()` is a billed read — keep the
  checks minimal on the hot path (push/pull); document the read cost.
- Firebase Auth accounts cannot be disabled from a client (needs the Admin SDK); "block" is the
  Firestore flag enforced by rules. The console creates no accounts (since 2026-12-04 not even
  its own sign-in registers one): the client registers on a till and the admin attaches them.

## Client
- Transport: `PlatformApi` (lib/core/platform/) over the same REST plumbing as FirebaseTransport
  (auth, refresh, Value encoding): `claimPlatform(code)`, `myPlatformRole()`, `listAdmins`,
  `appointAdmin(email)`, `setAdminActive`, `listStores` (all, paged), `storeDetail`,
  `setStoreBlocked`, `setStorePlan/notes`, `listProfiles` (paged, search by e-mail prefix),
  `setProfileBlocked`, `addMember(store, uid)`, `removeMember`, `createStoreForClient`.
- The sync engine writes `profiles/{uid}` on sign-in/sign-up and maps permission errors caused by
  blocking to a new `SyncErrorKind.blocked` with a clear message.
- UI «Платформа» (route `/platform`), outside the shop's PIN session:
  - entry: a small link «Платформа DreamPOS» on the login screen and in Settings → Синхронизация;
  - cloud sign-in (reuse `SyncSignInForm`, without registration: on 2026-12-04 the owner asked to
    keep only the sign-in here; a cloud account is created in the setup wizard, «Подключиться к
    существующему магазину» → «Нет аккаунта? Зарегистрироваться», or in Настройки › Синхронизация
    of a till that is not connected yet), then: if the platform is unclaimed —
    «Регистрация владельца платформы» (one-time code field + confirmation); if the user is not a
    platform admin — a clear «нет доступа» screen;
  - console tabs: «Магазины» (list with search, environment, blocked badge, members, devices,
    last activity; detail with block/unblock + reason, plan, notes, members add/remove),
    «Пользователи» (profiles, search, block/unblock, stores they belong to), «Администраторы»
    (owner only: appoint by e-mail, deactivate/reactivate), «Обзор» (counts).
  - Every destructive action confirms and requires a reason; loading/error/empty states;
    390/1024/1440; ru/uz/ky/en.
- Shop UI: when sync fails with `blocked`, the sync status shows «Магазин заблокирован
  администратором платформы» (or account blocked) — local work continues offline.

## Tests
- Rules logic mirrored in the in-memory Firestore emulator used by firebase_transport_test
  (claim once with the right code only; admin vs member vs stranger matrix; blocked store/account
  cannot push/pull; nobody deletes; super admin cannot appoint admins).
- PlatformApi MockClient tests; widget tests for claim, console tabs, block flows; screenshots.
- Rules compile and deploy to `dreampos-37b53` (the owner's project; no production data yet).
