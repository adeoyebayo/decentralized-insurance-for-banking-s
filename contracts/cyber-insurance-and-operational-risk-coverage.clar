;; Cyber Insurance and Operational Risk Coverage Smart Contract
;; Provides comprehensive cyber insurance coverage for banking institutions
;; Handles risk assessment, premium calculation, policy management, and claims processing

;; Contract constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-policy-expired (err u104))
(define-constant err-claim-already-processed (err u105))
(define-constant err-insufficient-coverage (err u106))
(define-constant err-invalid-risk-score (err u107))

;; Data variables
(define-data-var next-policy-id uint u1)
(define-data-var next-claim-id uint u1)
(define-data-var total-premiums-collected uint u0)
(define-data-var total-claims-paid uint u0)
(define-data-var contract-active bool true)

;; Risk assessment levels
(define-constant risk-level-low u1)
(define-constant risk-level-medium u2)
(define-constant risk-level-high u3)
(define-constant risk-level-critical u4)

;; Policy status constants
(define-constant policy-status-active u1)
(define-constant policy-status-expired u2)
(define-constant policy-status-cancelled u3)

;; Claim status constants
(define-constant claim-status-submitted u1)
(define-constant claim-status-under-review u2)
(define-constant claim-status-approved u3)
(define-constant claim-status-rejected u4)
(define-constant claim-status-paid u5)

;; Data maps for storing policy information
(define-map policies 
  { policy-id: uint }
  {
    bank-address: principal,
    coverage-amount: uint,
    premium-amount: uint,
    risk-level: uint,
    start-block: uint,
    end-block: uint,
    policy-status: uint,
    coverage-types: (list 10 uint)
  }
)

;; Data maps for storing claim information
(define-map claims
  { claim-id: uint }
  {
    policy-id: uint,
    claimant: principal,
    claim-amount: uint,
    incident-type: uint,
    claim-status: uint,
    submitted-block: uint,
    description: (string-ascii 500)
  }
)

;; Map to track bank risk profiles
(define-map bank-risk-profiles
  { bank-address: principal }
  {
    risk-score: uint,
    previous-claims: uint,
    total-coverage: uint,
    security-rating: uint,
    last-assessment-block: uint
  }
)

;; Map to track authorized assessors
(define-map authorized-assessors principal bool)

;; Coverage type definitions
(define-constant coverage-data-breach u1)
(define-constant coverage-cyber-attack u2)
(define-constant coverage-system-failure u3)
(define-constant coverage-operational-error u4)
(define-constant coverage-third-party-liability u5)

;; Initialize contract owner as authorized assessor
(map-set authorized-assessors contract-owner true)

;; Read-only functions

;; Get policy details
(define-read-only (get-policy (policy-id uint))
  (map-get? policies { policy-id: policy-id })
)

;; Get claim details
(define-read-only (get-claim (claim-id uint))
  (map-get? claims { claim-id: claim-id })
)

;; Get bank risk profile
(define-read-only (get-bank-risk-profile (bank-address principal))
  (map-get? bank-risk-profiles { bank-address: bank-address })
)

;; Check if address is authorized assessor
(define-read-only (is-authorized-assessor (assessor principal))
  (default-to false (map-get? authorized-assessors assessor))
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-policies: (- (var-get next-policy-id) u1),
    total-claims: (- (var-get next-claim-id) u1),
    total-premiums-collected: (var-get total-premiums-collected),
    total-claims-paid: (var-get total-claims-paid),
    contract-active: (var-get contract-active)
  }
)

;; Calculate premium based on risk assessment
(define-read-only (calculate-premium (coverage-amount uint) (risk-level uint))
  (let ((base-rate (if (is-eq risk-level risk-level-low) u50
                   (if (is-eq risk-level risk-level-medium) u100
                   (if (is-eq risk-level risk-level-high) u200
                   u400)))))
    (* coverage-amount (/ base-rate u10000))
  )
)

;; Check if policy is active
(define-read-only (is-policy-active (policy-id uint))
  (match (map-get? policies { policy-id: policy-id })
    policy-data (and 
                  (is-eq (get policy-status policy-data) policy-status-active)
                  (< block-height (get end-block policy-data))
                )
    false
  )
)

;; Public functions

;; Create new insurance policy
(define-public (create-policy (coverage-amount uint) (coverage-types (list 10 uint)) (duration-blocks uint))
  (let (
    (policy-id (var-get next-policy-id))
    (risk-profile (default-to 
                    { risk-score: u50, previous-claims: u0, total-coverage: u0, security-rating: u3, last-assessment-block: u0 }
                    (map-get? bank-risk-profiles { bank-address: tx-sender })
                  ))
    (risk-level (calculate-risk-level (get risk-score risk-profile)))
    (premium (calculate-premium coverage-amount risk-level))
    (end-block (+ block-height duration-blocks))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (> coverage-amount u0) err-invalid-amount)
    (asserts! (> duration-blocks u0) err-invalid-amount)
    
    ;; Store policy information
    (map-set policies 
      { policy-id: policy-id }
      {
        bank-address: tx-sender,
        coverage-amount: coverage-amount,
        premium-amount: premium,
        risk-level: risk-level,
        start-block: block-height,
        end-block: end-block,
        policy-status: policy-status-active,
        coverage-types: coverage-types
      }
    )
    
    ;; Update risk profile
    (map-set bank-risk-profiles
      { bank-address: tx-sender }
      (merge risk-profile {
        total-coverage: (+ (get total-coverage risk-profile) coverage-amount),
        last-assessment-block: block-height
      })
    )
    
    ;; Update contract statistics
    (var-set next-policy-id (+ policy-id u1))
    (var-set total-premiums-collected (+ (var-get total-premiums-collected) premium))
    
    (ok policy-id)
  )
)

;; Submit insurance claim
(define-public (submit-claim (policy-id uint) (claim-amount uint) (incident-type uint) (description (string-ascii 500)))
  (let (
    (claim-id (var-get next-claim-id))
    (policy-data (unwrap! (map-get? policies { policy-id: policy-id }) err-not-found))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-eq tx-sender (get bank-address policy-data)) err-unauthorized)
    (asserts! (is-policy-active policy-id) err-policy-expired)
    (asserts! (<= claim-amount (get coverage-amount policy-data)) err-insufficient-coverage)
    (asserts! (> claim-amount u0) err-invalid-amount)
    
    ;; Store claim information
    (map-set claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        claimant: tx-sender,
        claim-amount: claim-amount,
        incident-type: incident-type,
        claim-status: claim-status-submitted,
        submitted-block: block-height,
        description: description
      }
    )
    
    ;; Update next claim ID
    (var-set next-claim-id (+ claim-id u1))
    
    (ok claim-id)
  )
)

;; Process claim (authorized assessors only)
(define-public (process-claim (claim-id uint) (approved bool))
  (let (
    (claim-data (unwrap! (map-get? claims { claim-id: claim-id }) err-not-found))
    (new-status (if approved claim-status-approved claim-status-rejected))
  )
    (asserts! (is-authorized-assessor tx-sender) err-unauthorized)
    (asserts! (is-eq (get claim-status claim-data) claim-status-under-review) err-claim-already-processed)
    
    ;; Update claim status
    (map-set claims
      { claim-id: claim-id }
      (merge claim-data { claim-status: new-status })
    )
    
    (ok new-status)
  )
)

;; Set claim under review (authorized assessors only)
(define-public (set-claim-under-review (claim-id uint))
  (let (
    (claim-data (unwrap! (map-get? claims { claim-id: claim-id }) err-not-found))
  )
    (asserts! (is-authorized-assessor tx-sender) err-unauthorized)
    (asserts! (is-eq (get claim-status claim-data) claim-status-submitted) err-claim-already-processed)
    
    ;; Update claim status to under review
    (map-set claims
      { claim-id: claim-id }
      (merge claim-data { claim-status: claim-status-under-review })
    )
    
    (ok true)
  )
)

;; Admin functions (contract owner only)

;; Add authorized assessor
(define-public (add-authorized-assessor (assessor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-assessors assessor true)
    (ok true)
  )
)

;; Remove authorized assessor
(define-public (remove-authorized-assessor (assessor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-delete authorized-assessors assessor)
    (ok true)
  )
)

;; Update bank risk profile (authorized assessors only)
(define-public (update-risk-profile (bank-address principal) (risk-score uint) (security-rating uint))
  (let (
    (current-profile (default-to 
                       { risk-score: u50, previous-claims: u0, total-coverage: u0, security-rating: u3, last-assessment-block: u0 }
                       (map-get? bank-risk-profiles { bank-address: bank-address })
                     ))
  )
    (asserts! (is-authorized-assessor tx-sender) err-unauthorized)
    (asserts! (<= risk-score u100) err-invalid-risk-score)
    (asserts! (<= security-rating u5) err-invalid-risk-score)
    
    ;; Update risk profile
    (map-set bank-risk-profiles
      { bank-address: bank-address }
      (merge current-profile {
        risk-score: risk-score,
        security-rating: security-rating,
        last-assessment-block: block-height
      })
    )
    
    (ok true)
  )
)

;; Toggle contract active status (owner only)
(define-public (toggle-contract-status)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-active (not (var-get contract-active)))
    (ok (var-get contract-active))
  )
)

;; Private functions

;; Calculate risk level based on risk score
(define-private (calculate-risk-level (risk-score uint))
  (if (<= risk-score u25) risk-level-low
  (if (<= risk-score u50) risk-level-medium
  (if (<= risk-score u75) risk-level-high
  risk-level-critical)))
)


;; title: cyber-insurance-and-operational-risk-coverage
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

