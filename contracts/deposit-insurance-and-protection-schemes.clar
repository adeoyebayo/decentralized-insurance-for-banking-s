;; Deposit Insurance and Protection Schemes Smart Contract
;; Manages deposit protection schemes and insurance coverage for banking institutions
;; Handles deposit coverage tracking, premium collection, and claim processing

;; Contract constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-amount (err u203))
(define-constant err-insufficient-funds (err u204))
(define-constant err-scheme-inactive (err u205))
(define-constant err-deposit-limit-exceeded (err u206))
(define-constant err-invalid-coverage-ratio (err u207))
(define-constant err-bank-not-registered (err u208))

;; Data variables
(define-data-var next-scheme-id uint u1)
(define-data-var next-deposit-id uint u1)
(define-data-var total-insurance-pool uint u0)
(define-data-var total-covered-deposits uint u0)
(define-data-var minimum-coverage-ratio uint u8000) ;; 80% in basis points
(define-data-var maximum-deposit-coverage uint u250000000000) ;; 250,000 STX in microSTX
(define-data-var contract-active bool true)

;; Scheme status constants
(define-constant scheme-status-active u1)
(define-constant scheme-status-suspended u2)
(define-constant scheme-status-terminated u3)

;; Deposit status constants
(define-constant deposit-status-active u1)
(define-constant deposit-status-withdrawn u2)
(define-constant deposit-status-claimed u3)

;; Bank tier constants for risk categorization
(define-constant bank-tier-premium u1)
(define-constant bank-tier-standard u2)
(define-constant bank-tier-community u3)
(define-constant bank-tier-high-risk u4)

;; Data maps for insurance schemes
(define-map insurance-schemes
  { scheme-id: uint }
  {
    scheme-name: (string-ascii 100),
    managing-bank: principal,
    coverage-limit: uint,
    premium-rate: uint,
    scheme-status: uint,
    total-deposits: uint,
    total-premiums: uint,
    creation-block: uint,
    participant-banks: (list 50 principal)
  }
)

;; Data maps for tracking individual deposits
(define-map insured-deposits
  { deposit-id: uint }
  {
    depositor: principal,
    bank: principal,
    scheme-id: uint,
    deposit-amount: uint,
    coverage-amount: uint,
    deposit-status: uint,
    deposit-block: uint,
    maturity-block: uint
  }
)

;; Map to track registered banks
(define-map registered-banks
  { bank-address: principal }
  {
    bank-name: (string-ascii 100),
    bank-tier: uint,
    total-deposits: uint,
    premium-rate: uint,
    compliance-score: uint,
    registration-block: uint,
    is-active: bool
  }
)

;; Map to track bank scheme participations
(define-map bank-scheme-participation
  { bank-address: principal, scheme-id: uint }
  {
    joined-block: uint,
    total-deposits: uint,
    premiums-paid: uint,
    is-active: bool
  }
)

;; Map to track insurance pool contributions
(define-map pool-contributions
  { contributor: principal }
  {
    total-contributed: uint,
    last-contribution-block: uint,
    contribution-count: uint
  }
)

;; Map to track coverage ratios per scheme
(define-map scheme-coverage-ratios
  { scheme-id: uint }
  {
    total-deposits: uint,
    available-coverage: uint,
    coverage-ratio: uint,
    last-updated-block: uint
  }
)

;; Read-only functions

;; Get insurance scheme details
(define-read-only (get-insurance-scheme (scheme-id uint))
  (map-get? insurance-schemes { scheme-id: scheme-id })
)

;; Get deposit details
(define-read-only (get-insured-deposit (deposit-id uint))
  (map-get? insured-deposits { deposit-id: deposit-id })
)

;; Get registered bank details
(define-read-only (get-registered-bank (bank-address principal))
  (map-get? registered-banks { bank-address: bank-address })
)

;; Get bank scheme participation
(define-read-only (get-bank-participation (bank-address principal) (scheme-id uint))
  (map-get? bank-scheme-participation { bank-address: bank-address, scheme-id: scheme-id })
)

;; Get coverage ratio for scheme
(define-read-only (get-scheme-coverage-ratio (scheme-id uint))
  (map-get? scheme-coverage-ratios { scheme-id: scheme-id })
)

;; Get contract statistics
(define-read-only (get-contract-statistics)
  {
    total-schemes: (- (var-get next-scheme-id) u1),
    total-deposits: (- (var-get next-deposit-id) u1),
    insurance-pool-size: (var-get total-insurance-pool),
    covered-deposits: (var-get total-covered-deposits),
    minimum-coverage-ratio: (var-get minimum-coverage-ratio),
    maximum-deposit-coverage: (var-get maximum-deposit-coverage),
    contract-active: (var-get contract-active)
  }
)

;; Calculate premium based on deposit amount and bank tier
(define-read-only (calculate-premium (deposit-amount uint) (bank-tier uint))
  (let ((base-rate (if (is-eq bank-tier bank-tier-premium) u25
                   (if (is-eq bank-tier bank-tier-standard) u50
                   (if (is-eq bank-tier bank-tier-community) u100
                   u200)))))
    (* deposit-amount (/ base-rate u10000))
  )
)

;; Check if bank is registered and active
(define-read-only (is-bank-active (bank-address principal))
  (match (map-get? registered-banks { bank-address: bank-address })
    bank-data (get is-active bank-data)
    false
  )
)

;; Calculate coverage amount based on deposit
(define-read-only (calculate-coverage-amount (deposit-amount uint))
  (if (<= deposit-amount (var-get maximum-deposit-coverage))
    deposit-amount
    (var-get maximum-deposit-coverage)
  )
)

;; Public functions

;; Register a new bank
(define-public (register-bank (bank-name (string-ascii 100)) (bank-tier uint))
  (let (
    (premium-rate (calculate-premium u1000000 bank-tier)) ;; Base rate for 1 STX
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (<= bank-tier bank-tier-high-risk) err-invalid-amount)
    (asserts! (>= bank-tier bank-tier-premium) err-invalid-amount)
    
    ;; Register bank
    (map-set registered-banks
      { bank-address: tx-sender }
      {
        bank-name: bank-name,
        bank-tier: bank-tier,
        total-deposits: u0,
        premium-rate: premium-rate,
        compliance-score: u100,
        registration-block: block-height,
        is-active: true
      }
    )
    
    (ok true)
  )
)

;; Create new insurance scheme
(define-public (create-insurance-scheme (scheme-name (string-ascii 100)) (coverage-limit uint) (premium-rate uint))
  (let (
    (scheme-id (var-get next-scheme-id))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-bank-active tx-sender) err-bank-not-registered)
    (asserts! (> coverage-limit u0) err-invalid-amount)
    (asserts! (> premium-rate u0) err-invalid-amount)
    
    ;; Create insurance scheme
    (map-set insurance-schemes
      { scheme-id: scheme-id }
      {
        scheme-name: scheme-name,
        managing-bank: tx-sender,
        coverage-limit: coverage-limit,
        premium-rate: premium-rate,
        scheme-status: scheme-status-active,
        total-deposits: u0,
        total-premiums: u0,
        creation-block: block-height,
        participant-banks: (list tx-sender)
      }
    )
    
    ;; Initialize coverage ratio
    (map-set scheme-coverage-ratios
      { scheme-id: scheme-id }
      {
        total-deposits: u0,
        available-coverage: coverage-limit,
        coverage-ratio: u10000, ;; 100% initially
        last-updated-block: block-height
      }
    )
    
    ;; Update next scheme ID
    (var-set next-scheme-id (+ scheme-id u1))
    
    (ok scheme-id)
  )
)

;; Join insurance scheme
(define-public (join-insurance-scheme (scheme-id uint))
  (let (
    (scheme-data (unwrap! (map-get? insurance-schemes { scheme-id: scheme-id }) err-not-found))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-bank-active tx-sender) err-bank-not-registered)
    (asserts! (is-eq (get scheme-status scheme-data) scheme-status-active) err-scheme-inactive)
    
    ;; Add bank to scheme participation
    (map-set bank-scheme-participation
      { bank-address: tx-sender, scheme-id: scheme-id }
      {
        joined-block: block-height,
        total-deposits: u0,
        premiums-paid: u0,
        is-active: true
      }
    )
    
    (ok true)
  )
)

;; Create insured deposit
(define-public (create-insured-deposit (scheme-id uint) (depositor principal) (deposit-amount uint) (maturity-blocks uint))
  (let (
    (deposit-id (var-get next-deposit-id))
    (scheme-data (unwrap! (map-get? insurance-schemes { scheme-id: scheme-id }) err-not-found))
    (coverage-amount (calculate-coverage-amount deposit-amount))
    (premium-amount (calculate-premium deposit-amount bank-tier-standard))
    (maturity-block (+ block-height maturity-blocks))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-bank-active tx-sender) err-bank-not-registered)
    (asserts! (is-eq (get scheme-status scheme-data) scheme-status-active) err-scheme-inactive)
    (asserts! (> deposit-amount u0) err-invalid-amount)
    (asserts! (<= coverage-amount (get coverage-limit scheme-data)) err-deposit-limit-exceeded)
    
    ;; Create insured deposit
    (map-set insured-deposits
      { deposit-id: deposit-id }
      {
        depositor: depositor,
        bank: tx-sender,
        scheme-id: scheme-id,
        deposit-amount: deposit-amount,
        coverage-amount: coverage-amount,
        deposit-status: deposit-status-active,
        deposit-block: block-height,
        maturity-block: maturity-block
      }
    )
    
    ;; Update scheme totals
    (map-set insurance-schemes
      { scheme-id: scheme-id }
      (merge scheme-data {
        total-deposits: (+ (get total-deposits scheme-data) deposit-amount),
        total-premiums: (+ (get total-premiums scheme-data) premium-amount)
      })
    )
    
    ;; Update bank participation
    (match (map-get? bank-scheme-participation { bank-address: tx-sender, scheme-id: scheme-id })
      participation-data
        (map-set bank-scheme-participation
          { bank-address: tx-sender, scheme-id: scheme-id }
          (merge participation-data {
            total-deposits: (+ (get total-deposits participation-data) deposit-amount),
            premiums-paid: (+ (get premiums-paid participation-data) premium-amount)
          })
        )
      ;; Bank not in scheme, auto-join
      (map-set bank-scheme-participation
        { bank-address: tx-sender, scheme-id: scheme-id }
        {
          joined-block: block-height,
          total-deposits: deposit-amount,
          premiums-paid: premium-amount,
          is-active: true
        }
      )
    )
    
    ;; Update contract totals
    (var-set next-deposit-id (+ deposit-id u1))
    (var-set total-covered-deposits (+ (var-get total-covered-deposits) coverage-amount))
    
    (ok deposit-id)
  )
)

;; Process deposit withdrawal
(define-public (withdraw-deposit (deposit-id uint))
  (let (
    (deposit-data (unwrap! (map-get? insured-deposits { deposit-id: deposit-id }) err-not-found))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (or (is-eq tx-sender (get depositor deposit-data)) 
                  (is-eq tx-sender (get bank deposit-data))) err-unauthorized)
    (asserts! (is-eq (get deposit-status deposit-data) deposit-status-active) err-unauthorized)
    (asserts! (>= block-height (get maturity-block deposit-data)) err-unauthorized)
    
    ;; Update deposit status to withdrawn
    (map-set insured-deposits
      { deposit-id: deposit-id }
      (merge deposit-data { deposit-status: deposit-status-withdrawn })
    )
    
    ;; Update total covered deposits
    (var-set total-covered-deposits 
             (- (var-get total-covered-deposits) (get coverage-amount deposit-data)))
    
    (ok true)
  )
)

;; Admin functions (contract owner only)

;; Update minimum coverage ratio
(define-public (update-minimum-coverage-ratio (new-ratio uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-ratio u10000) err-invalid-coverage-ratio)
    (var-set minimum-coverage-ratio new-ratio)
    (ok new-ratio)
  )
)

;; Update maximum deposit coverage
(define-public (update-maximum-deposit-coverage (new-maximum uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-maximum u0) err-invalid-amount)
    (var-set maximum-deposit-coverage new-maximum)
    (ok new-maximum)
  )
)

;; Suspend insurance scheme
(define-public (suspend-insurance-scheme (scheme-id uint))
  (let (
    (scheme-data (unwrap! (map-get? insurance-schemes { scheme-id: scheme-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Update scheme status
    (map-set insurance-schemes
      { scheme-id: scheme-id }
      (merge scheme-data { scheme-status: scheme-status-suspended })
    )
    
    (ok true)
  )
)

;; Toggle contract active status
(define-public (toggle-contract-status)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-active (not (var-get contract-active)))
    (ok (var-get contract-active))
  )
)

;; Private functions

;; Update scheme coverage ratio
(define-private (update-coverage-ratio (scheme-id uint) (new-deposits uint))
  (match (map-get? scheme-coverage-ratios { scheme-id: scheme-id })
    current-ratio
      (let (
        (updated-deposits (+ (get total-deposits current-ratio) new-deposits))
        (new-coverage-ratio (if (> updated-deposits u0)
                             (/ (* (get available-coverage current-ratio) u10000) updated-deposits)
                             u10000))
      )
        (map-set scheme-coverage-ratios
          { scheme-id: scheme-id }
          {
            total-deposits: updated-deposits,
            available-coverage: (get available-coverage current-ratio),
            coverage-ratio: new-coverage-ratio,
            last-updated-block: block-height
          }
        )
        (ok new-coverage-ratio)
      )
    (err err-not-found)
  )
)


;; title: deposit-insurance-and-protection-schemes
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

