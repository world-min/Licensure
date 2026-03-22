# Licensure

A professional certification registry built on the Stacks blockchain. Licensure provides an immutable, transparent, and tamper-resistant on-chain record of occupational licenses, continuing education (CE) credits, and disciplinary history for licensed professionals.

Regulatory boards can issue and manage licenses, professionals can submit CE credit completions for review, and the public can verify license validity and disciplinary history without relying on centralized databases.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Constants and Status Codes](#constants-and-status-codes)
- [Data Structures](#data-structures)
- [Contract Functions](#contract-functions)
  - [Board Management](#board-management)
  - [License Issuance and Management](#license-issuance-and-management)
  - [Continuing Education Credits](#continuing-education-credits)
  - [Disciplinary Actions](#disciplinary-actions)
  - [Read-Only Queries](#read-only-queries)
- [Error Codes](#error-codes)
- [Installation](#installation)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Features

- **On-chain licensing boards** — The contract owner registers and manages regulatory bodies, each assigned a dedicated administrator.
- **License issuance** — Board administrators issue licenses to professionals with configurable durations and CE credit requirements.
- **License lifecycle management** — Supports renewal, reinstatement, expiry marking, and status tracking (active, expired, suspended, revoked, pending).
- **Renewal window enforcement** — Renewals are only permitted within approximately 30 days of expiry (or after the license has already expired), preventing premature renewals.
- **Continuing education credit tracking** — Professionals submit CE credit records; board administrators approve or reject them. Approved credits accumulate on the license record.
- **Disciplinary history** — Board administrators record disciplinary actions (warnings, fines, suspensions, revocations, probation) against license holders. Suspensions and revocations automatically update license status. Resolved actions restore suspended licenses.
- **Public verification** — Any caller can query license validity, CE requirement fulfillment, disciplinary records, and expiry countdowns without signing a transaction.
- **Index maps for off-chain indexing** — Holder-to-license and board-to-license indexes provide efficient lookups. Auto-incrementing nonce counters support off-chain event indexing.

---

## Architecture Overview

The contract is organized around four primary entities:

```
Contract Owner
    |
    +-- registers --> Boards (regulatory bodies)
                          |
                          +-- board admin issues --> Licenses (professional credentials)
                                                          |
                                                          +-- holder submits --> CE Records
                                                          |                         |
                                                          |                    board admin approves/rejects
                                                          |
                                                          +-- board admin records --> Disciplinary Actions
```

Access control has three tiers:

| Role | Permissions |
|---|---|
| Contract owner | Register boards, update board admins, activate/deactivate boards |
| Board administrator | Issue and manage licenses, approve/reject CE credits, record and resolve disciplinary actions |
| License holder | Submit CE credit records for their own licenses |
| Public | All read-only queries |

---

## Constants and Status Codes

### License Statuses

| Constant | Value | Meaning |
|---|---|---|
| `STATUS-ACTIVE` | 1 | License is valid and current |
| `STATUS-EXPIRED` | 2 | License has passed its expiry date or was administratively expired |
| `STATUS-SUSPENDED` | 3 | License is temporarily suspended |
| `STATUS-REVOKED` | 4 | License has been permanently revoked |
| `STATUS-PENDING` | 5 | License is pending activation |

### Disciplinary Action Types

| Constant | Value | Effect on License |
|---|---|---|
| `DISCIPLINE-WARNING` | 1 | No status change |
| `DISCIPLINE-FINE` | 2 | No status change |
| `DISCIPLINE-SUSPENSION` | 3 | Sets license status to `STATUS-SUSPENDED` |
| `DISCIPLINE-REVOCATION` | 4 | Sets license status to `STATUS-REVOKED` |
| `DISCIPLINE-PROBATION` | 5 | No status change |

### CE Credit Statuses

| Constant | Value | Meaning |
|---|---|---|
| `CE-PENDING` | 1 | Awaiting board review |
| `CE-APPROVED` | 2 | Approved; credits added to license |
| `CE-REJECTED` | 3 | Rejected by board administrator |

### Renewal Window

`RENEWAL-WINDOW` is set to `4320` blocks, which approximates 30 days at a 10-minute average block time on the Stacks blockchain.

---

## Data Structures

### `boards`

Stores licensing board records, keyed by `board-id`.

| Field | Type | Description |
|---|---|---|
| `name` | `string-ascii 128` | Human-readable name of the board |
| `profession` | `string-ascii 64` | Profession or industry regulated |
| `admin` | `principal` | Stacks address of the board administrator |
| `active` | `bool` | Whether the board is currently active |
| `created-at` | `uint` | Block height at which the board was registered |

### `licenses`

Core license records, keyed by `license-id`.

| Field | Type | Description |
|---|---|---|
| `holder` | `principal` | Address of the licensed professional |
| `board-id` | `uint` | Issuing board identifier |
| `license-type` | `string-ascii 64` | Category or type of license |
| `license-number` | `string-ascii 32` | Human-readable license number |
| `issued-at` | `uint` | Block height of original issuance |
| `expires-at` | `uint` | Block height at which license expires |
| `renewed-at` | `uint` | Block height of most recent renewal |
| `status` | `uint` | Current license status code |
| `ce-credits` | `uint` | Total approved CE credits accumulated |
| `ce-required` | `uint` | CE credits required for the license period |
| `notes` | `string-ascii 256` | Administrative notes |

### `ce-records`

Continuing education submissions, keyed by `ce-id`.

| Field | Type | Description |
|---|---|---|
| `license-id` | `uint` | Associated license |
| `holder` | `principal` | License holder who submitted |
| `board-id` | `uint` | Board responsible for review |
| `provider` | `string-ascii 128` | CE course provider name |
| `course-title` | `string-ascii 128` | Name of the completed course |
| `credits` | `uint` | Number of CE credits claimed |
| `completed-at` | `uint` | Block height when course was completed |
| `submitted-at` | `uint` | Block height of submission |
| `reviewed-at` | `uint` | Block height of board review (`u0` if pending) |
| `status` | `uint` | CE record status code |
| `reviewer` | `(optional principal)` | Address of reviewing board admin |
| `notes` | `string-ascii 256` | Submission or rejection notes |

### `disciplinary-records`

Disciplinary action records, keyed by `discipline-id`.

| Field | Type | Description |
|---|---|---|
| `license-id` | `uint` | License subject to the action |
| `holder` | `principal` | Affected license holder |
| `board-id` | `uint` | Issuing board |
| `action-type` | `uint` | Disciplinary action type code |
| `reason` | `string-ascii 512` | Detailed reason for the action |
| `issued-by` | `principal` | Board administrator who issued the action |
| `issued-at` | `uint` | Block height of issuance |
| `effective-at` | `uint` | Block height when action takes effect |
| `expires-at` | `(optional uint)` | Block height when action expires, if applicable |
| `resolved` | `bool` | Whether the action has been resolved |
| `resolved-at` | `(optional uint)` | Block height of resolution |
| `resolution` | `string-ascii 256` | Description of how the action was resolved |

### Index Maps

| Map | Key | Value | Capacity |
|---|---|---|---|
| `holder-licenses` | `principal` | List of license IDs | Up to 16 per holder |
| `board-licenses` | `board-id` | List of license IDs | Up to 500 per board |
| `license-ce-records` | `license-id` | List of CE record IDs | Up to 64 per license |
| `license-discipline-records` | `license-id` | List of disciplinary record IDs | Up to 32 per license |
| `board-admin-index` | `principal` | Board ID | One board per admin |

---

## Contract Functions

### Board Management

All board management functions are restricted to the contract owner unless otherwise noted.

---

#### `register-board`

```clarity
(register-board
  (name       (string-ascii 128))
  (profession (string-ascii 64))
  (admin      principal)
)
```

Registers a new licensing board. The contract owner provides the board name, the profession it regulates, and the principal that will serve as the board administrator. Returns the new `board-id` on success.

**Access:** Contract owner only.

**Returns:** `(ok uint)` — the assigned board ID.

---

#### `update-board-admin`

```clarity
(update-board-admin
  (board-id  uint)
  (new-admin principal)
)
```

Transfers board administration to a new principal. Clears the old admin from the `board-admin-index` and registers the new one. Can be called by either the contract owner or the current board admin.

**Access:** Contract owner or current board admin.

**Returns:** `(ok true)`.

---

#### `deactivate-board`

```clarity
(deactivate-board (board-id uint))
```

Marks a board as inactive. Inactive boards cannot have new licenses issued against them.

**Access:** Contract owner only.

**Returns:** `(ok true)`.

---

#### `reactivate-board`

```clarity
(reactivate-board (board-id uint))
```

Restores a previously deactivated board to active status.

**Access:** Contract owner only.

**Returns:** `(ok true)`.

---

### License Issuance and Management

All license management functions require the caller to be the administrator of the board associated with the license.

---

#### `issue-license`

```clarity
(issue-license
  (holder          principal)
  (board-id        uint)
  (license-type    (string-ascii 64))
  (license-number  (string-ascii 32))
  (duration-blocks uint)
  (ce-required     uint)
  (notes           (string-ascii 256))
)
```

Issues a new license to a professional. The license expiry is set to `current-block-height + duration-blocks`. The license is immediately set to `STATUS-ACTIVE` with zero CE credits accumulated. The license ID is appended to both the holder index and the board index.

**Access:** Board admin of the specified board.

**Parameters:**

| Parameter | Description |
|---|---|
| `holder` | Stacks principal receiving the license |
| `board-id` | ID of the issuing board (must be active) |
| `license-type` | Category of license (e.g., `"Registered Nurse"`) |
| `license-number` | Human-readable license number (e.g., `"RN-2024-00123"`) |
| `duration-blocks` | License validity period in blocks |
| `ce-required` | CE credits required before next renewal |
| `notes` | Administrative notes |

**Returns:** `(ok uint)` — the new license ID.

---

#### `renew-license`

```clarity
(renew-license
  (license-id      uint)
  (duration-blocks uint)
)
```

Renews an existing license by extending the expiry date by `duration-blocks` beyond the current `expires-at` value. Renewal is only permitted when the license is within the `RENEWAL-WINDOW` (approximately 30 days) of expiry or has already expired. Revoked and suspended licenses cannot be renewed. Sets status back to `STATUS-ACTIVE`.

**Access:** Board admin.

**Returns:** `(ok uint)` — the new `expires-at` block height.

---

#### `update-license-notes`

```clarity
(update-license-notes
  (license-id uint)
  (notes      (string-ascii 256))
)
```

Updates the administrative notes field on a license record.

**Access:** Board admin.

**Returns:** `(ok true)`.

---

#### `update-ce-requirement`

```clarity
(update-ce-requirement
  (license-id  uint)
  (ce-required uint)
)
```

Updates the number of CE credits required for the license period. Useful when board requirements change after initial issuance.

**Access:** Board admin.

**Returns:** `(ok true)`.

---

#### `mark-license-expired`

```clarity
(mark-license-expired (license-id uint))
```

Administratively sets a license status to `STATUS-EXPIRED`. Useful for correcting records or handling licenses that should have expired but were not automatically marked. Cannot be applied to revoked licenses.

**Access:** Board admin.

**Returns:** `(ok true)`.

---

#### `reinstate-license`

```clarity
(reinstate-license
  (license-id        uint)
  (extension-blocks  uint)
)
```

Reinstates a previously expired or suspended license to `STATUS-ACTIVE` and sets a new expiry of `current-block-height + extension-blocks`. Cannot be applied to revoked licenses.

**Access:** Board admin.

**Returns:** `(ok true)`.

---

### Continuing Education Credits

---

#### `submit-ce-credits`

```clarity
(submit-ce-credits
  (license-id   uint)
  (provider     (string-ascii 128))
  (course-title (string-ascii 128))
  (credits      uint)
  (completed-at uint)
  (notes        (string-ascii 256))
)
```

Allows a license holder to submit a CE credit record for board review. The submission is created with `CE-PENDING` status. The caller must be the holder of the specified license. The CE record ID is appended to the `license-ce-records` index.

**Access:** License holder only (`tx-sender` must equal the license `holder` field).

**Parameters:**

| Parameter | Description |
|---|---|
| `license-id` | License to which the credits apply |
| `provider` | Name of the CE course provider |
| `course-title` | Title of the completed course |
| `credits` | Number of CE credits claimed |
| `completed-at` | Block height when the course was completed |
| `notes` | Supporting notes or documentation references |

**Returns:** `(ok uint)` — the new CE record ID.

---

#### `approve-ce-credits`

```clarity
(approve-ce-credits (ce-id uint))
```

Approves a pending CE submission. Sets the CE record status to `CE-APPROVED`, records the reviewer and review block height, and adds the credited amount to the license's `ce-credits` total. Cannot be called on already-reviewed submissions.

**Access:** Board admin of the board associated with the CE record.

**Returns:** `(ok true)`.

---

#### `reject-ce-credits`

```clarity
(reject-ce-credits
  (ce-id uint)
  (notes (string-ascii 256))
)
```

Rejects a pending CE submission. Sets the CE record status to `CE-REJECTED` and records the reviewer, review block height, and rejection notes. No credits are added to the license. Cannot be called on already-reviewed submissions.

**Access:** Board admin.

**Returns:** `(ok true)`.

---

### Disciplinary Actions

---

#### `record-disciplinary-action`

```clarity
(record-disciplinary-action
  (license-id   uint)
  (action-type  uint)
  (reason       (string-ascii 512))
  (effective-at uint)
  (expires-at   (optional uint))
)
```

Records a disciplinary action against a license holder. When `action-type` is `DISCIPLINE-SUSPENSION` (`u3`), the license status is automatically set to `STATUS-SUSPENDED`. When `action-type` is `DISCIPLINE-REVOCATION` (`u4`), the license status is set to `STATUS-REVOKED`. All other action types record the action without changing license status. Cannot record actions against already-revoked licenses.

**Access:** Board admin.

**Parameters:**

| Parameter | Description |
|---|---|
| `license-id` | License subject to the action |
| `action-type` | One of the `DISCIPLINE-*` constants (1–5) |
| `reason` | Detailed description of the violation or basis for action |
| `effective-at` | Block height at which the action becomes effective |
| `expires-at` | Optional block height at which the action expires |

**Returns:** `(ok uint)` — the new disciplinary record ID.

---

#### `resolve-disciplinary-action`

```clarity
(resolve-disciplinary-action
  (discipline-id uint)
  (resolution    (string-ascii 256))
)
```

Marks a disciplinary action as resolved. Records the resolution block height and description. If the action was a suspension and the license is still in `STATUS-SUSPENDED`, the license is automatically restored to `STATUS-ACTIVE`. Cannot resolve an already-resolved action.

**Access:** Board admin.

**Returns:** `(ok true)`.

---

### Read-Only Queries

All read-only functions are publicly accessible without a transaction.

---

#### `get-board`

```clarity
(get-board (board-id uint))
```

Returns the full board record for the given board ID.

**Returns:** `(ok { name, profession, admin, active, created-at })` or `ERR-BOARD-NOT-FOUND`.

---

#### `get-license`

```clarity
(get-license (license-id uint))
```

Returns the complete license record for the given license ID.

**Returns:** `(ok { holder, board-id, license-type, license-number, issued-at, expires-at, renewed-at, status, ce-credits, ce-required, notes })` or `ERR-NOT-FOUND`.

---

#### `is-license-valid`

```clarity
(is-license-valid (license-id uint))
```

Returns `true` if the license status is `STATUS-ACTIVE` and the current block height is before `expires-at`. This is the primary function for third-party license verification.

**Returns:** `(ok bool)` or `ERR-NOT-FOUND`.

---

#### `ce-requirements-met`

```clarity
(ce-requirements-met (license-id uint))
```

Returns `true` if the license's accumulated `ce-credits` are greater than or equal to `ce-required`.

**Returns:** `(ok bool)` or `ERR-NOT-FOUND`.

---

#### `get-holder-license-ids`

```clarity
(get-holder-license-ids (holder principal))
```

Returns the list of license IDs associated with the given principal.

**Returns:** `(ok (list 16 uint))`.

---

#### `get-board-license-ids`

```clarity
(get-board-license-ids (board-id uint))
```

Returns the list of license IDs issued by the given board.

**Returns:** `(ok (list 500 uint))`.

---

#### `get-ce-record`

```clarity
(get-ce-record (ce-id uint))
```

Returns the full CE record for the given CE ID.

**Returns:** `(ok { license-id, holder, board-id, provider, course-title, credits, completed-at, submitted-at, reviewed-at, status, reviewer, notes })` or `ERR-CE-NOT-FOUND`.

---

#### `get-license-ce-ids`

```clarity
(get-license-ce-ids (license-id uint))
```

Returns the list of CE record IDs associated with a license.

**Returns:** `(ok (list 64 uint))`.

---

#### `get-disciplinary-record`

```clarity
(get-disciplinary-record (discipline-id uint))
```

Returns the full disciplinary record for the given ID.

**Returns:** `(ok { license-id, holder, board-id, action-type, reason, issued-by, issued-at, effective-at, expires-at, resolved, resolved-at, resolution })` or `ERR-DISCIPLINE-NOT-FOUND`.

---

#### `get-license-discipline-ids`

```clarity
(get-license-discipline-ids (license-id uint))
```

Returns the list of disciplinary record IDs associated with a license.

**Returns:** `(ok (list 32 uint))`.

---

#### `get-board-id-by-admin`

```clarity
(get-board-id-by-admin (admin principal))
```

Looks up the board ID administered by the given principal.

**Returns:** `(ok { board-id: uint })` or `ERR-BOARD-NOT-FOUND`.

---

#### `get-counters`

```clarity
(get-counters)
```

Returns the current nonce counters for all entity types. Useful for off-chain indexers to determine how many records exist without iterating.

**Returns:**
```clarity
(ok {
  licenses:    uint,
  boards:      uint,
  ce-records:  uint,
  disciplines: uint
})
```

---

#### `blocks-until-expiry`

```clarity
(blocks-until-expiry (license-id uint))
```

Returns the number of blocks remaining until a license expires. Returns `u0` if the license has already expired.

**Returns:** `(ok uint)` or `ERR-NOT-FOUND`.

---

#### `get-license-status-label`

```clarity
(get-license-status-label (license-id uint))
```

Returns a human-readable string label for the current license status. Possible values are `"active"`, `"expired"`, `"suspended"`, `"revoked"`, `"pending"`, or `"unknown"`.

**Returns:** `(ok (string-ascii 9))` or `ERR-NOT-FOUND`.

---

## Error Codes

| Constant | Code | Description |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | u100 | Caller does not have permission for this action |
| `ERR-ALREADY-EXISTS` | u101 | Record already exists |
| `ERR-NOT-FOUND` | u102 | License record not found |
| `ERR-INVALID-PARAM` | u103 | One or more parameters are invalid or empty |
| `ERR-LICENSE-EXPIRED` | u104 | License has expired |
| `ERR-LICENSE-SUSPENDED` | u105 | License is currently suspended |
| `ERR-LICENSE-REVOKED` | u106 | License has been revoked; action not permitted |
| `ERR-BOARD-NOT-FOUND` | u107 | No board exists with the given ID |
| `ERR-BOARD-INACTIVE` | u108 | Board is deactivated; cannot issue licenses |
| `ERR-CE-ALREADY-APPROVED` | u109 | CE record has already been reviewed |
| `ERR-CE-NOT-FOUND` | u110 | No CE record exists with the given ID |
| `ERR-DISCIPLINE-NOT-FOUND` | u111 | No disciplinary record exists with the given ID |
| `ERR-NOT-BOARD-ADMIN` | u112 | Caller is not the administrator of the relevant board |
| `ERR-RENEWAL-TOO-EARLY` | u113 | License is not yet within the renewal window |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (optional, for off-chain tooling)
- [Git](https://git-scm.com/)

### Clone and Initialize

```bash
git clone https://github.com/your-org/licensure.git
cd licensure
```

### Initialize a Clarinet Project (if starting fresh)

```bash
clarinet new licensure
cd licensure
```

Place `Licensure.clar` in the `contracts/` directory.

### Register the Contract

Add the contract to `Clarinet.toml`:

```toml
[contracts.licensure]
path = "contracts/Licensure.clar"
clarity_version = 3
epoch = "3.0"
```

### Check the Contract

```bash
clarinet check
```

This runs the Clarity static analysis and reports any syntax or type errors.

### Run Tests

```bash
clarinet test
```

Place test files (TypeScript using `@hirosystems/clarinet-sdk`) in the `tests/` directory.

### Open the REPL

```bash
clarinet console
```

Use the REPL to call contract functions interactively during development.

---

## Deployment

### Local Development (Clarinet Devnet)

Start a local Stacks devnet:

```bash
clarinet devnet start
```

The contract is automatically deployed to the devnet at the address specified in `Clarinet.toml`. The deploying wallet becomes the `CONTRACT-OWNER`.

### Testnet Deployment

1. Configure your testnet wallet in `settings/Testnet.toml`.
2. Acquire testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).
3. Deploy using the Clarinet CLI:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

Clarinet generates a deployment plan under `deployments/` which you can review before applying.

### Mainnet Deployment

1. Configure your mainnet wallet in `settings/Mainnet.toml`. Store private keys securely and never commit them to version control.
2. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Audit the generated deployment plan at `deployments/default.mainnet-plan.yaml`.
4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

The address used to deploy the contract becomes the permanent `CONTRACT-OWNER` and cannot be changed after deployment. Ensure this is a multisig or properly secured wallet for production use.

### Post-Deployment Setup

After deployment, the contract owner should perform the following initial setup steps:

1. **Register licensing boards** — Call `register-board` for each regulatory body that will use the system, supplying the board name, profession, and administrator address.
2. **Verify board admins** — Confirm that each board administrator address can successfully call `issue-license` for their board.
3. **Verify read-only access** — Call `get-counters` and `get-board` to confirm the contract is responding correctly.

---

## Usage Examples

The following examples use the Clarinet console (`clarinet console`) with the default deployer wallet acting as the contract owner.

### Register a Board

```clarity
(contract-call? .licensure register-board
  "State Board of Nursing"
  "Registered Nurse"
  'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM
)
;; Returns (ok u0) — board ID 0
```

### Issue a License

The following call must be made by the board admin (`ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM`):

```clarity
(contract-call? .licensure issue-license
  'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG  ;; license holder
  u0                                             ;; board-id
  "Registered Nurse"
  "RN-2025-00001"
  u52560                                         ;; ~1 year in blocks
  u30                                            ;; 30 CE credits required
  "Initial licensure"
)
;; Returns (ok u0) — license ID 0
```

### Submit CE Credits (as license holder)

```clarity
(contract-call? .licensure submit-ce-credits
  u0                              ;; license-id
  "American Nurses Association"
  "Infection Control Update 2025"
  u5                              ;; credits
  stacks-block-height
  "Certificate uploaded to IPFS: ipfs://Qm..."
)
;; Returns (ok u0) — CE record ID 0
```

### Approve CE Credits (as board admin)

```clarity
(contract-call? .licensure approve-ce-credits u0)
;; Returns (ok true)
```

### Verify a License (public)

```clarity
(contract-call? .licensure is-license-valid u0)
;; Returns (ok true) if active and not expired

(contract-call? .licensure get-license-status-label u0)
;; Returns (ok "active")

(contract-call? .licensure blocks-until-expiry u0)
;; Returns (ok u52103) — blocks remaining
```

### Record a Disciplinary Action (as board admin)

```clarity
(contract-call? .licensure record-disciplinary-action
  u0                              ;; license-id
  u2                              ;; DISCIPLINE-FINE
  "Failure to maintain required CE credits for renewal period 2024."
  stacks-block-height
  none
)
;; Returns (ok u0) — disciplinary record ID 0
```

---

## Security Considerations

- **Contract owner key security** — The `CONTRACT-OWNER` is fixed at deployment as the `tx-sender` of the deploy transaction. Use a hardware wallet or multisig address. There is no mechanism to rotate the contract owner after deployment.
- **One admin per board** — The `board-admin-index` enforces a single administrator per principal. Assigning one principal as admin for multiple boards is not supported by default; each board must have a distinct admin address.
- **List capacity limits** — Index lists have hard capacity limits (16 licenses per holder, 500 per board, 64 CE records per license, 32 disciplinary records per license). Applications should monitor these limits and implement off-chain indexing for high-volume use cases.
- **CE credit overflow** — CE credits are accumulated as unsigned integers. Boards should audit accumulated credits periodically, as there is no automatic reset between license periods.
- **Renewal window arithmetic** — The `renew-license` function subtracts `stacks-block-height` from `expires-at`. Ensure the license has not already expired by more blocks than the subtraction would underflow before calling this function. The contract guards against early renewal but the expired path is safe.
- **No on-chain document storage** — The contract stores metadata and credit counts on-chain but does not store certificates, diplomas, or supporting documents. References to off-chain storage systems (e.g., IPFS hashes in the `notes` fields) should be used for supporting documentation.
- **Disciplinary record permanence** — Disciplinary records cannot be deleted from the chain. Resolution marks them as resolved but the original record remains publicly visible. This is by design for accountability.

---

## License

This project is released under the MIT License. See `LICENSE` for details.