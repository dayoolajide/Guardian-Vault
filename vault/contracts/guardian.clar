;; Guardian Vault Smart Contract
;; A robust vault system for managing secured holdings between property owners and occupants

;; Constants
(define-constant vault-administrator tx-sender)
(define-constant err-admin-only (err u100))
(define-constant err-vault-missing (err u101))
(define-constant err-access-denied (err u102))
(define-constant err-wrong-phase (err u103))
(define-constant err-low-balance (err u104))
(define-constant err-duplicate-vault (err u105))
(define-constant err-bad-quantity (err u106))
(define-constant err-conflict-pending (err u107))
(define-constant err-distribution-failed (err u108))

;; Vault phases
(define-constant phase-live u1)
(define-constant phase-finalized u2)
(define-constant phase-contested u3)
(define-constant phase-voided u4)

;; Data Variables
(define-data-var vault-sequence uint u0)
(define-data-var protocol-cut-rate uint u2) ;; 2% protocol cut

;; Data Maps
(define-map vaults
  uint
  {
    proprietor: principal,
    occupant: principal,
    holding-sum: uint,
    phase: uint,
    inception-block: uint,
    proprietor-consent: uint,
    occupant-consent: uint,
    conflict-note: (optional (string-utf8 256))
  }
)

(define-map participant-vaults
  principal
  (list 100 uint)
)

(define-map vault-holdings
  uint
  uint
)

;; Read-only functions
(define-read-only (fetch-vault (vault-ref uint))
  (map-get? vaults vault-ref)
)

(define-read-only (fetch-vault-holding (vault-ref uint))
  (default-to u0 (map-get? vault-holdings vault-ref))
)

(define-read-only (fetch-participant-vaults (participant principal))
  (default-to (list) (map-get? participant-vaults participant))
)

(define-read-only (calculate-protocol-cut (sum uint))
  (/ (* sum (var-get protocol-cut-rate)) u100)
)

(define-read-only (fetch-vault-sequence)
  (var-get vault-sequence)
)

(define-read-only (is-vault-administrator)
  (is-eq tx-sender vault-administrator)
)

;; Private functions
(define-private (link-participant-vault (participant principal) (vault-ref uint))
  (let
    (
      (existing-vaults (default-to (list) (map-get? participant-vaults participant)))
    )
    (map-set participant-vaults participant (unwrap! (as-max-len? (append existing-vaults vault-ref) u100) false))
  )
)

;; Public functions
(define-public (establish-vault (proprietor principal) (occupant principal) (sum uint))
  (let
    (
      (vault-ref (+ (var-get vault-sequence) u1))
      (current-block block-height)
    )
    (asserts! (> sum u0) err-bad-quantity)
    (asserts! (not (is-eq proprietor occupant)) err-access-denied)
    (asserts! (is-none (map-get? vaults vault-ref)) err-duplicate-vault)
    
    ;; Transfer holding to contract
    (try! (stx-transfer? sum tx-sender (as-contract tx-sender)))
    
    ;; Create vault record
    (map-set vaults vault-ref {
      proprietor: proprietor,
      occupant: occupant,
      holding-sum: sum,
      phase: phase-live,
      inception-block: current-block,
      proprietor-consent: u0,
      occupant-consent: u0,
      conflict-note: none
    })
    
    ;; Set vault holding
    (map-set vault-holdings vault-ref sum)
    
    ;; Update sequence and participant vaults
    (var-set vault-sequence vault-ref)
    (link-participant-vault proprietor vault-ref)
    (link-participant-vault occupant vault-ref)
    
    (ok vault-ref)
  )
)

(define-public (grant-consent (vault-ref uint))
  (let
    (
      (vault (unwrap! (map-get? vaults vault-ref) err-vault-missing))
      (is-proprietor (is-eq tx-sender (get proprietor vault)))
      (is-occupant (is-eq tx-sender (get occupant vault)))
    )
    (asserts! (or is-proprietor is-occupant) err-access-denied)
    (asserts! (is-eq (get phase vault) phase-live) err-wrong-phase)
    
    (if is-proprietor
      (map-set vaults vault-ref (merge vault { proprietor-consent: u1 }))
      (map-set vaults vault-ref (merge vault { occupant-consent: u1 }))
    )
    (ok true)
  )
)

(define-public (distribute-holding (vault-ref uint) (proprietor-portion uint) (occupant-portion uint))
  (let
    (
      (vault (unwrap! (map-get? vaults vault-ref) err-vault-missing))
      (current-holding (fetch-vault-holding vault-ref))
      (combined-portions (+ proprietor-portion occupant-portion))
      (protocol-cut (calculate-protocol-cut current-holding))
      (distributable-sum (- current-holding protocol-cut))
    )
    (asserts! (is-eq (get phase vault) phase-live) err-wrong-phase)
    (asserts! (is-eq (get proprietor-consent vault) u1) err-distribution-failed)
    (asserts! (is-eq (get occupant-consent vault) u1) err-distribution-failed)
    (asserts! (is-eq combined-portions u100) err-distribution-failed)
    (asserts! (> current-holding u0) err-low-balance)
    
    (let
      (
        (proprietor-allocation (/ (* distributable-sum proprietor-portion) u100))
        (occupant-allocation (/ (* distributable-sum occupant-portion) u100))
      )
      ;; Transfer funds
      (try! (as-contract (stx-transfer? proprietor-allocation tx-sender (get proprietor vault))))
      (try! (as-contract (stx-transfer? occupant-allocation tx-sender (get occupant vault))))
      (try! (as-contract (stx-transfer? protocol-cut tx-sender vault-administrator)))
      
      ;; Update vault phase
      (map-set vaults vault-ref (merge vault { phase: phase-finalized }))
      (map-set vault-holdings vault-ref u0)
      
      (ok true)
    )
  )
)

(define-public (raise-conflict (vault-ref uint) (grievance (string-utf8 256)))
  (let
    (
      (vault (unwrap! (map-get? vaults vault-ref) err-vault-missing))
    )
    (asserts! (or (is-eq tx-sender (get proprietor vault)) 
                  (is-eq tx-sender (get occupant vault))) err-access-denied)
    (asserts! (is-eq (get phase vault) phase-live) err-wrong-phase)
    
    (map-set vaults vault-ref (merge vault { 
      phase: phase-contested,
      conflict-note: (some grievance)
    }))
    (ok true)
  )
)

(define-public (adjudicate-conflict (vault-ref uint) (proprietor-portion uint) (occupant-portion uint))
  (let
    (
      (vault (unwrap! (map-get? vaults vault-ref) err-vault-missing))
      (current-holding (fetch-vault-holding vault-ref))
      (combined-portions (+ proprietor-portion occupant-portion))
      (protocol-cut (calculate-protocol-cut current-holding))
      (distributable-sum (- current-holding protocol-cut))
    )
    (asserts! (is-vault-administrator) err-admin-only)
    (asserts! (is-eq (get phase vault) phase-contested) err-wrong-phase)
    (asserts! (is-eq combined-portions u100) err-distribution-failed)
    (asserts! (> current-holding u0) err-low-balance)
    
    (let
      (
        (proprietor-allocation (/ (* distributable-sum proprietor-portion) u100))
        (occupant-allocation (/ (* distributable-sum occupant-portion) u100))
      )
      ;; Transfer funds
      (try! (as-contract (stx-transfer? proprietor-allocation tx-sender (get proprietor vault))))
      (try! (as-contract (stx-transfer? occupant-allocation tx-sender (get occupant vault))))
      (try! (as-contract (stx-transfer? protocol-cut tx-sender vault-administrator)))
      
      ;; Update vault phase
      (map-set vaults vault-ref (merge vault { phase: phase-finalized }))
      (map-set vault-holdings vault-ref u0)
      
      (ok true)
    )
  )
)

(define-public (void-vault (vault-ref uint))
  (let
    (
      (vault (unwrap! (map-get? vaults vault-ref) err-vault-missing))
      (current-holding (fetch-vault-holding vault-ref))
    )
    (asserts! (or (is-eq tx-sender (get proprietor vault)) 
                  (is-eq tx-sender (get occupant vault))) err-access-denied)
    (asserts! (is-eq (get phase vault) phase-live) err-wrong-phase)
    (asserts! (is-eq (get proprietor-consent vault) u1) err-wrong-phase)
    (asserts! (is-eq (get occupant-consent vault) u1) err-wrong-phase)
    
    ;; Refund to occupant
    (try! (as-contract (stx-transfer? current-holding tx-sender (get occupant vault))))
    
    ;; Update phase
    (map-set vaults vault-ref (merge vault { phase: phase-voided }))
    (map-set vault-holdings vault-ref u0)
    
    (ok true)
  )
)

(define-public (configure-protocol-cut (new-rate uint))
  (begin
    (asserts! (is-vault-administrator) err-admin-only)
    (asserts! (<= new-rate u10) err-bad-quantity) ;; Max 10%
    (var-set protocol-cut-rate new-rate)
    (ok true)
  )
)