;; Licensure.clar
;; Professional certification registry for occupational licenses,
;; continuing education (CE) credits, and disciplinary history on-chain.

;; ---------------------------------------------------------------------------
;; Constants
;; ---------------------------------------------------------------------------

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED          (err u100))
(define-constant ERR-ALREADY-EXISTS          (err u101))
(define-constant ERR-NOT-FOUND               (err u102))
(define-constant ERR-INVALID-PARAM           (err u103))
(define-constant ERR-LICENSE-EXPIRED         (err u104))
(define-constant ERR-LICENSE-SUSPENDED       (err u105))
(define-constant ERR-LICENSE-REVOKED         (err u106))
(define-constant ERR-BOARD-NOT-FOUND         (err u107))
(define-constant ERR-BOARD-INACTIVE          (err u108))
(define-constant ERR-CE-ALREADY-APPROVED     (err u109))
(define-constant ERR-CE-NOT-FOUND            (err u110))
(define-constant ERR-DISCIPLINE-NOT-FOUND    (err u111))
(define-constant ERR-NOT-BOARD-ADMIN         (err u112))
(define-constant ERR-RENEWAL-TOO-EARLY       (err u113))

;; License status codes
(define-constant STATUS-ACTIVE     u1)
(define-constant STATUS-EXPIRED    u2)
(define-constant STATUS-SUSPENDED  u3)
(define-constant STATUS-REVOKED    u4)
(define-constant STATUS-PENDING    u5)

;; Disciplinary action types
(define-constant DISCIPLINE-WARNING    u1)
(define-constant DISCIPLINE-FINE       u2)
(define-constant DISCIPLINE-SUSPENSION u3)
(define-constant DISCIPLINE-REVOCATION u4)
(define-constant DISCIPLINE-PROBATION  u5)

;; CE credit status
(define-constant CE-PENDING  u1)
(define-constant CE-APPROVED u2)
(define-constant CE-REJECTED u3)

;; Minimum blocks before expiry that renewal is allowed (~30 days at ~10 min/block)
(define-constant RENEWAL-WINDOW u4320)

;; ---------------------------------------------------------------------------
;; Data Variables
;; ---------------------------------------------------------------------------

(define-data-var license-nonce         uint u0)
(define-data-var board-nonce           uint u0)
(define-data-var ce-record-nonce       uint u0)
(define-data-var discipline-nonce      uint u0)

;; ---------------------------------------------------------------------------
;; Data Maps
;; ---------------------------------------------------------------------------

;; Licensing boards / regulatory bodies
(define-map boards
  { board-id: uint }
  {
    name:        (string-ascii 128),
    profession:  (string-ascii 64),
    admin:       principal,
    active:      bool,
    created-at:  uint
  }
)

;; Map board admin principal -> board-id for quick lookup
(define-map board-admin-index
  { admin: principal }
  { board-id: uint }
)

;; Core license records
(define-map licenses
  { license-id: uint }
  {
    holder:         principal,
    board-id:       uint,
    license-type:   (string-ascii 64),
    license-number: (string-ascii 32),
    issued-at:      uint,
    expires-at:     uint,
    renewed-at:     uint,
    status:         uint,
    ce-credits:     uint,
    ce-required:    uint,
    notes:          (string-ascii 256)
  }
)

;; Index: holder -> list of license IDs (up to 16 licenses per holder)
(define-map holder-licenses
  { holder: principal }
  { ids: (list 16 uint) }
)

;; Index: board -> list of license IDs (up to 500 per board)
(define-map board-licenses
  { board-id: uint }
  { ids: (list 500 uint) }
)

;; Continuing education credit submissions
(define-map ce-records
  { ce-id: uint }
  {
    license-id:   uint,
    holder:       principal,
    board-id:     uint,
    provider:     (string-ascii 128),
    course-title: (string-ascii 128),
    credits:      uint,
    completed-at: uint,
    submitted-at: uint,
    reviewed-at:  uint,
    status:       uint,
    reviewer:     (optional principal),
    notes:        (string-ascii 256)
  }
)

;; Index: license-id -> list of CE record IDs (up to 64 per license)
(define-map license-ce-records
  { license-id: uint }
  { ids: (list 64 uint) }
)

;; Disciplinary action records
(define-map disciplinary-records
  { discipline-id: uint }
  {
    license-id:   uint,
    holder:       principal,
    board-id:     uint,
    action-type:  uint,
    reason:       (string-ascii 512),
    issued-by:    principal,
    issued-at:    uint,
    effective-at: uint,
    expires-at:   (optional uint),
    resolved:     bool,
    resolved-at:  (optional uint),
    resolution:   (string-ascii 256)
  }
)

;; Index: license-id -> list of discipline IDs (up to 32 per license)
(define-map license-discipline-records
  { license-id: uint }
  { ids: (list 32 uint) }
)

;; ---------------------------------------------------------------------------
;; Private Helpers
;; ---------------------------------------------------------------------------

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (get-board-admin (board-id uint))
  (match (map-get? boards { board-id: board-id })
    board (some (get admin board))
    none
  )
)

(define-private (is-board-admin (board-id uint))
  (match (get-board-admin board-id)
    admin (is-eq tx-sender admin)
    false
  )
)

(define-private (board-is-active (board-id uint))
  (match (map-get? boards { board-id: board-id })
    board (get active board)
    false
  )
)

(define-private (next-license-id)
  (let ((current (var-get license-nonce)))
    (var-set license-nonce (+ current u1))
    current
  )
)

(define-private (next-board-id)
  (let ((current (var-get board-nonce)))
    (var-set board-nonce (+ current u1))
    current
  )
)

(define-private (next-ce-id)
  (let ((current (var-get ce-record-nonce)))
    (var-set ce-record-nonce (+ current u1))
    current
  )
)

(define-private (next-discipline-id)
  (let ((current (var-get discipline-nonce)))
    (var-set discipline-nonce (+ current u1))
    current
  )
)

(define-private (append-to-holder-list (holder principal) (license-id uint))
  (let (
    (current (default-to { ids: (list) } (map-get? holder-licenses { holder: holder })))
    (updated  (unwrap! (as-max-len? (append (get ids current) license-id) u16) false))
  )
    (map-set holder-licenses { holder: holder } { ids: updated })
    true
  )
)

(define-private (append-to-board-list (board-id uint) (license-id uint))
  (let (
    (current (default-to { ids: (list) } (map-get? board-licenses { board-id: board-id })))
    (updated  (unwrap! (as-max-len? (append (get ids current) license-id) u500) false))
  )
    (map-set board-licenses { board-id: board-id } { ids: updated })
    true
  )
)

(define-private (append-to-ce-list (license-id uint) (ce-id uint))
  (let (
    (current (default-to { ids: (list) } (map-get? license-ce-records { license-id: license-id })))
    (updated  (unwrap! (as-max-len? (append (get ids current) ce-id) u64) false))
  )
    (map-set license-ce-records { license-id: license-id } { ids: updated })
    true
  )
)

(define-private (append-to-discipline-list (license-id uint) (discipline-id uint))
  (let (
    (current (default-to { ids: (list) } (map-get? license-discipline-records { license-id: license-id })))
    (updated  (unwrap! (as-max-len? (append (get ids current) discipline-id) u32) false))
  )
    (map-set license-discipline-records { license-id: license-id } { ids: updated })
    true
  )
)

;; ---------------------------------------------------------------------------
;; Board Management (contract owner only)
;; ---------------------------------------------------------------------------

;; Register a new licensing board
(define-public (register-board
    (name       (string-ascii 128))
    (profession (string-ascii 64))
    (admin      principal)
  )
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0)       ERR-INVALID-PARAM)
    (asserts! (> (len profession) u0) ERR-INVALID-PARAM)
    (let ((board-id (next-board-id)))
      (map-set boards { board-id: board-id }
        {
          name:       name,
          profession: profession,
          admin:      admin,
          active:     true,
          created-at: stacks-block-height
        }
      )
      (map-set board-admin-index { admin: admin } { board-id: board-id })
      (ok board-id)
    )
  )
)

;; Update board admin
(define-public (update-board-admin (board-id uint) (new-admin principal))
  (let ((board (unwrap! (map-get? boards { board-id: board-id }) ERR-BOARD-NOT-FOUND)))
    (asserts! (or (is-contract-owner) (is-eq tx-sender (get admin board))) ERR-NOT-AUTHORIZED)
    (map-delete board-admin-index { admin: (get admin board) })
    (map-set boards { board-id: board-id }
      (merge board { admin: new-admin })
    )
    (map-set board-admin-index { admin: new-admin } { board-id: board-id })
    (ok true)
  )
)

;; Deactivate a board
(define-public (deactivate-board (board-id uint))
  (let ((board (unwrap! (map-get? boards { board-id: board-id }) ERR-BOARD-NOT-FOUND)))
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (map-set boards { board-id: board-id } (merge board { active: false }))
    (ok true)
  )
)

;; Reactivate a board
(define-public (reactivate-board (board-id uint))
  (let ((board (unwrap! (map-get? boards { board-id: board-id }) ERR-BOARD-NOT-FOUND)))
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (map-set boards { board-id: board-id } (merge board { active: true }))
    (ok true)
  )
)

;; ---------------------------------------------------------------------------
;; License Issuance and Management (board admins)
;; ---------------------------------------------------------------------------

;; Issue a new license to a professional
(define-public (issue-license
    (holder          principal)
    (board-id        uint)
    (license-type    (string-ascii 64))
    (license-number  (string-ascii 32))
    (duration-blocks uint)
    (ce-required     uint)
    (notes           (string-ascii 256))
  )
  (begin
    (asserts! (is-board-admin board-id)   ERR-NOT-BOARD-ADMIN)
    (asserts! (board-is-active board-id)  ERR-BOARD-INACTIVE)
    (asserts! (> (len license-type) u0)   ERR-INVALID-PARAM)
    (asserts! (> (len license-number) u0) ERR-INVALID-PARAM)
    (asserts! (> duration-blocks u0)      ERR-INVALID-PARAM)
    (let (
      (license-id (next-license-id))
      (issued-at  stacks-block-height)
      (expires-at (+ stacks-block-height duration-blocks))
    )
      (map-set licenses { license-id: license-id }
        {
          holder:         holder,
          board-id:       board-id,
          license-type:   license-type,
          license-number: license-number,
          issued-at:      issued-at,
          expires-at:     expires-at,
          renewed-at:     issued-at,
          status:         STATUS-ACTIVE,
          ce-credits:     u0,
          ce-required:    ce-required,
          notes:          notes
        }
      )
      (append-to-holder-list holder license-id)
      (append-to-board-list  board-id license-id)
      (ok license-id)
    )
  )
)

;; Renew an existing license - extends expiry by duration-blocks from current expiry
(define-public (renew-license (license-id uint) (duration-blocks uint))
  (let (
    (lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-board-admin (get board-id lic))                    ERR-NOT-BOARD-ADMIN)
    (asserts! (not (is-eq (get status lic) STATUS-REVOKED))          ERR-LICENSE-REVOKED)
    (asserts! (not (is-eq (get status lic) STATUS-SUSPENDED))        ERR-LICENSE-SUSPENDED)
    (asserts! (> duration-blocks u0)                                 ERR-INVALID-PARAM)
    ;; Allow renewal only within the renewal window or after expiry
    (asserts!
      (or
        (<= (get expires-at lic) stacks-block-height)
        (<= (- (get expires-at lic) stacks-block-height) RENEWAL-WINDOW)
      )
      ERR-RENEWAL-TOO-EARLY
    )
    (let ((new-expires (+ (get expires-at lic) duration-blocks)))
      (map-set licenses { license-id: license-id }
        (merge lic {
          expires-at: new-expires,
          renewed-at: stacks-block-height,
          status:     STATUS-ACTIVE
        })
      )
      (ok new-expires)
    )
  )
)

;; Update license notes (board admin only)
(define-public (update-license-notes (license-id uint) (notes (string-ascii 256)))
  (let ((lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-NOT-FOUND)))
    (asserts! (is-board-admin (get board-id lic)) ERR-NOT-BOARD-ADMIN)
    (map-set licenses { license-id: license-id } (merge lic { notes: notes }))
    (ok true)
  )
)

;; Update CE requirement for a license (board admin only)
(define-public (update-ce-requirement (license-id uint) (ce-required uint))
  (let ((lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-NOT-FOUND)))
    (asserts! (is-board-admin (get board-id lic)) ERR-NOT-BOARD-ADMIN)
    (map-set licenses { license-id: license-id } (merge lic { ce-required: ce-required }))
    (ok true)
  )
)

;; Manually set license status to expired (e.g. for administrative correction)
(define-public (mark-license-expired (license-id uint))
  (let ((lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-NOT-FOUND)))
    (asserts! (is-board-admin (get board-id lic))           ERR-NOT-BOARD-ADMIN)
    (asserts! (not (is-eq (get status lic) STATUS-REVOKED)) ERR-LICENSE-REVOKED)
    (map-set licenses { license-id: license-id } (merge lic { status: STATUS-EXPIRED }))
    (ok true)
  )
)

;; Reinstate a previously expired or administratively inactive license
(define-public (reinstate-license (license-id uint) (extension-blocks uint))
  (let ((lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-NOT-FOUND)))
    (asserts! (is-board-admin (get board-id lic))           ERR-NOT-BOARD-ADMIN)
    (asserts! (not (is-eq (get status lic) STATUS-REVOKED)) ERR-LICENSE-REVOKED)
    (asserts! (> extension-blocks u0)                       ERR-INVALID-PARAM)
    (map-set licenses { license-id: license-id }
      (merge lic {
        status:     STATUS-ACTIVE,
        expires-at: (+ stacks-block-height extension-blocks),
        renewed-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; ---------------------------------------------------------------------------
;; Continuing Education Credits
;; ---------------------------------------------------------------------------

;; Holder submits a CE credit record for board review
(define-public (submit-ce-credits
    (license-id   uint)
    (provider     (string-ascii 128))
    (course-title (string-ascii 128))
    (credits      uint)
    (completed-at uint)
    (notes        (string-ascii 256))
  )
  (let ((lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get holder lic)) ERR-NOT-AUTHORIZED)
    (asserts! (> credits u0)                     ERR-INVALID-PARAM)
    (asserts! (> (len provider) u0)              ERR-INVALID-PARAM)
    (asserts! (> (len course-title) u0)          ERR-INVALID-PARAM)
    (let ((ce-id (next-ce-id)))
      (map-set ce-records { ce-id: ce-id }
        {
          license-id:   license-id,
          holder:       tx-sender,
          board-id:     (get board-id lic),
          provider:     provider,
          course-title: course-title,
          credits:      credits,
          completed-at: completed-at,
          submitted-at: stacks-block-height,
          reviewed-at:  u0,
          status:       CE-PENDING,
          reviewer:     none,
          notes:        notes
        }
      )
      (append-to-ce-list license-id ce-id)
      (ok ce-id)
    )
  )
)

;; Board admin approves a CE submission - credits are added to the license total
(define-public (approve-ce-credits (ce-id uint))
  (let (
    (ce  (unwrap! (map-get? ce-records { ce-id: ce-id })                      ERR-CE-NOT-FOUND))
    (lic (unwrap! (map-get? licenses   { license-id: (get license-id ce) })   ERR-NOT-FOUND))
  )
    (asserts! (is-board-admin (get board-id ce)) ERR-NOT-BOARD-ADMIN)
    (asserts! (is-eq (get status ce) CE-PENDING) ERR-CE-ALREADY-APPROVED)
    (map-set ce-records { ce-id: ce-id }
      (merge ce {
        status:      CE-APPROVED,
        reviewed-at: stacks-block-height,
        reviewer:    (some tx-sender)
      })
    )
    (map-set licenses { license-id: (get license-id ce) }
      (merge lic { ce-credits: (+ (get ce-credits lic) (get credits ce)) })
    )
    (ok true)
  )
)

;; Board admin rejects a CE submission
(define-public (reject-ce-credits (ce-id uint) (notes (string-ascii 256)))
  (let ((ce (unwrap! (map-get? ce-records { ce-id: ce-id }) ERR-CE-NOT-FOUND)))
    (asserts! (is-board-admin (get board-id ce)) ERR-NOT-BOARD-ADMIN)
    (asserts! (is-eq (get status ce) CE-PENDING) ERR-CE-ALREADY-APPROVED)
    (map-set ce-records { ce-id: ce-id }
      (merge ce {
        status:      CE-REJECTED,
        reviewed-at: stacks-block-height,
        reviewer:    (some tx-sender),
        notes:       notes
      })
    )
    (ok true)
  )
)

;; ---------------------------------------------------------------------------
;; Disciplinary Actions (board admins)
;; ---------------------------------------------------------------------------

;; Record a disciplinary action against a license holder
(define-public (record-disciplinary-action
    (license-id   uint)
    (action-type  uint)
    (reason       (string-ascii 512))
    (effective-at uint)
    (expires-at   (optional uint))
  )
  (let ((lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-NOT-FOUND)))
    (asserts! (is-board-admin (get board-id lic))           ERR-NOT-BOARD-ADMIN)
    (asserts! (not (is-eq (get status lic) STATUS-REVOKED)) ERR-LICENSE-REVOKED)
    (asserts! (>= action-type DISCIPLINE-WARNING)           ERR-INVALID-PARAM)
    (asserts! (<= action-type DISCIPLINE-PROBATION)         ERR-INVALID-PARAM)
    (asserts! (> (len reason) u0)                           ERR-INVALID-PARAM)
    (let ((discipline-id (next-discipline-id)))
      ;; Update license status when action type requires it
      (if (is-eq action-type DISCIPLINE-REVOCATION)
        (map-set licenses { license-id: license-id }
          (merge lic { status: STATUS-REVOKED })
        )
        (if (is-eq action-type DISCIPLINE-SUSPENSION)
          (map-set licenses { license-id: license-id }
            (merge lic { status: STATUS-SUSPENDED })
          )
          true
        )
      )
      (map-set disciplinary-records { discipline-id: discipline-id }
        {
          license-id:   license-id,
          holder:       (get holder lic),
          board-id:     (get board-id lic),
          action-type:  action-type,
          reason:       reason,
          issued-by:    tx-sender,
          issued-at:    stacks-block-height,
          effective-at: effective-at,
          expires-at:   expires-at,
          resolved:     false,
          resolved-at:  none,
          resolution:   ""
        }
      )
      (append-to-discipline-list license-id discipline-id)
      (ok discipline-id)
    )
  )
)

;; Resolve a disciplinary action (e.g. suspension lifted, fine paid)
(define-public (resolve-disciplinary-action
    (discipline-id uint)
    (resolution    (string-ascii 256))
  )
  (let (
    (dr  (unwrap! (map-get? disciplinary-records { discipline-id: discipline-id }) ERR-DISCIPLINE-NOT-FOUND))
    (lic (unwrap! (map-get? licenses { license-id: (get license-id dr) })          ERR-NOT-FOUND))
  )
    (asserts! (is-board-admin (get board-id dr)) ERR-NOT-BOARD-ADMIN)
    (asserts! (not (get resolved dr))            ERR-INVALID-PARAM)
    (map-set disciplinary-records { discipline-id: discipline-id }
      (merge dr {
        resolved:    true,
        resolved-at: (some stacks-block-height),
        resolution:  resolution
      })
    )
    ;; If license was suspended due to this action, restore it to active
    (if (and
          (is-eq (get action-type dr) DISCIPLINE-SUSPENSION)
          (is-eq (get status lic) STATUS-SUSPENDED)
        )
      (map-set licenses { license-id: (get license-id dr) }
        (merge lic { status: STATUS-ACTIVE })
      )
      true
    )
    (ok true)
  )
)

;; ---------------------------------------------------------------------------
;; Read-Only Queries
;; ---------------------------------------------------------------------------

;; Get board details
(define-read-only (get-board (board-id uint))
  (ok (unwrap! (map-get? boards { board-id: board-id }) ERR-BOARD-NOT-FOUND))
)

;; Get full license record
(define-read-only (get-license (license-id uint))
  (ok (unwrap! (map-get? licenses { license-id: license-id }) ERR-NOT-FOUND))
)

;; Check whether a license is currently valid (active + not expired)
(define-read-only (is-license-valid (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    lic (ok (and
              (is-eq (get status lic) STATUS-ACTIVE)
              (> (get expires-at lic) stacks-block-height)
            ))
    ERR-NOT-FOUND
  )
)

;; Check whether CE requirements are met for a license
(define-read-only (ce-requirements-met (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    lic (ok (>= (get ce-credits lic) (get ce-required lic)))
    ERR-NOT-FOUND
  )
)

;; Get all license IDs held by a principal
(define-read-only (get-holder-license-ids (holder principal))
  (ok (get ids (default-to { ids: (list) } (map-get? holder-licenses { holder: holder }))))
)

;; Get all license IDs under a board
(define-read-only (get-board-license-ids (board-id uint))
  (ok (get ids (default-to { ids: (list) } (map-get? board-licenses { board-id: board-id }))))
)

;; Get a CE record
(define-read-only (get-ce-record (ce-id uint))
  (ok (unwrap! (map-get? ce-records { ce-id: ce-id }) ERR-CE-NOT-FOUND))
)

;; Get all CE record IDs for a license
(define-read-only (get-license-ce-ids (license-id uint))
  (ok (get ids (default-to { ids: (list) } (map-get? license-ce-records { license-id: license-id }))))
)

;; Get a disciplinary record
(define-read-only (get-disciplinary-record (discipline-id uint))
  (ok (unwrap! (map-get? disciplinary-records { discipline-id: discipline-id }) ERR-DISCIPLINE-NOT-FOUND))
)

;; Get all disciplinary record IDs for a license
(define-read-only (get-license-discipline-ids (license-id uint))
  (ok (get ids (default-to { ids: (list) } (map-get? license-discipline-records { license-id: license-id }))))
)

;; Get the board ID administered by a given principal
(define-read-only (get-board-id-by-admin (admin principal))
  (ok (unwrap! (map-get? board-admin-index { admin: admin }) ERR-BOARD-NOT-FOUND))
)

;; Get current nonce counters (useful for off-chain indexing)
(define-read-only (get-counters)
  (ok {
    licenses:    (var-get license-nonce),
    boards:      (var-get board-nonce),
    ce-records:  (var-get ce-record-nonce),
    disciplines: (var-get discipline-nonce)
  })
)

;; Get blocks remaining until license expiry (u0 if already expired)
(define-read-only (blocks-until-expiry (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    lic (ok (if (> (get expires-at lic) stacks-block-height)
              (- (get expires-at lic) stacks-block-height)
              u0
            ))
    ERR-NOT-FOUND
  )
)

;; Get human-readable status label for a license
(define-read-only (get-license-status-label (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    lic (ok (let ((s (get status lic)))
              (if (is-eq s STATUS-ACTIVE)    "active"
              (if (is-eq s STATUS-EXPIRED)   "expired"
              (if (is-eq s STATUS-SUSPENDED) "suspended"
              (if (is-eq s STATUS-REVOKED)   "revoked"
              (if (is-eq s STATUS-PENDING)   "pending"
              "unknown"
              )))))
            ))
    ERR-NOT-FOUND
  )
)
