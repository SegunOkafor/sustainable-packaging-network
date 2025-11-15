;; Packaging Circulation Manager
;; Manages reusable packaging inventory, circulation, returns, and incentives

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-invalid-amount (err u106))

;; Package status types
(define-constant status-available u1)
(define-constant status-in-use u2)
(define-constant status-returned u3)
(define-constant status-damaged u4)
(define-constant status-retired u5)

;; Data Variables
(define-data-var package-id-nonce uint u0)
(define-data-var participant-id-nonce uint u0)
(define-data-var total-packages-circulated uint u0)
(define-data-var total-returns uint u0)
(define-data-var total-waste-reduced uint u0)
(define-data-var base-reward-amount uint u100)

;; Data Maps

;; Package registry
(define-map packages
  { package-id: uint }
  {
    owner: principal,
    package-type: (string-ascii 50),
    status: uint,
    created-at: uint,
    last-updated: uint,
    circulation-count: uint,
    condition-score: uint,
    location: (string-ascii 100)
  }
)

;; Participant registry
(define-map participants
  { participant: principal }
  {
    participant-id: uint,
    total-returns: uint,
    total-rewards: uint,
    reputation-score: uint,
    joined-at: uint,
    is-verified: bool
  }
)

;; Return records
(define-map return-records
  { return-id: uint }
  {
    package-id: uint,
    participant: principal,
    returned-at: uint,
    condition-score: uint,
    reward-amount: uint,
    location: (string-ascii 100)
  }
)

;; Incentive balances
(define-map incentive-balances
  { participant: principal }
  { balance: uint }
)

;; Business registry
(define-map businesses
  { business: principal }
  {
    business-name: (string-ascii 100),
    registered-at: uint,
    packages-deployed: uint,
    is-active: bool
  }
)

;; Waste reduction tracking
(define-map waste-metrics
  { metric-id: uint }
  {
    timestamp: uint,
    packages-reused: uint,
    waste-diverted-grams: uint,
    carbon-offset-kg: uint
  }
)

;; Educational resources
(define-map educational-content
  { content-id: uint }
  {
    title: (string-ascii 100),
    content-type: (string-ascii 20),
    created-by: principal,
    created-at: uint,
    view-count: uint
  }
)

;; Read-only functions

(define-read-only (get-package (package-id uint))
  (map-get? packages { package-id: package-id })
)

(define-read-only (get-participant (participant principal))
  (map-get? participants { participant: participant })
)

(define-read-only (get-incentive-balance (participant principal))
  (default-to { balance: u0 } (map-get? incentive-balances { participant: participant }))
)

(define-read-only (get-return-record (return-id uint))
  (map-get? return-records { return-id: return-id })
)

(define-read-only (get-business (business principal))
  (map-get? businesses { business: business })
)

(define-read-only (get-waste-metrics (metric-id uint))
  (map-get? waste-metrics { metric-id: metric-id })
)

(define-read-only (get-educational-content (content-id uint))
  (map-get? educational-content { content-id: content-id })
)

(define-read-only (get-total-packages-circulated)
  (var-get total-packages-circulated)
)

(define-read-only (get-total-returns)
  (var-get total-returns)
)

(define-read-only (get-total-waste-reduced)
  (var-get total-waste-reduced)
)

(define-read-only (get-base-reward-amount)
  (var-get base-reward-amount)
)

;; Public functions

;; Register a new participant
(define-public (register-participant)
  (let
    (
      (participant tx-sender)
      (new-id (+ (var-get participant-id-nonce) u1))
    )
    (asserts! (is-none (map-get? participants { participant: participant })) err-already-exists)
    (map-set participants
      { participant: participant }
      {
        participant-id: new-id,
        total-returns: u0,
        total-rewards: u0,
        reputation-score: u100,
        joined-at: stacks-block-height,
        is-verified: false
      }
    )
    (map-set incentive-balances { participant: participant } { balance: u0 })
    (var-set participant-id-nonce new-id)
    (ok new-id)
  )
)

;; Register a business
(define-public (register-business (business-name (string-ascii 100)))
  (let
    (
      (business tx-sender)
    )
    (asserts! (is-none (map-get? businesses { business: business })) err-already-exists)
    (map-set businesses
      { business: business }
      {
        business-name: business-name,
        registered-at: stacks-block-height,
        packages-deployed: u0,
        is-active: true
      }
    )
    (ok true)
  )
)

;; Register a new package
(define-public (register-package (package-type (string-ascii 50)) (location (string-ascii 100)))
  (let
    (
      (new-id (+ (var-get package-id-nonce) u1))
      (business-info (unwrap! (map-get? businesses { business: tx-sender }) err-unauthorized))
    )
    (map-set packages
      { package-id: new-id }
      {
        owner: tx-sender,
        package-type: package-type,
        status: status-available,
        created-at: stacks-block-height,
        last-updated: stacks-block-height,
        circulation-count: u0,
        condition-score: u100,
        location: location
      }
    )
    (map-set businesses
      { business: tx-sender }
      (merge business-info { packages-deployed: (+ (get packages-deployed business-info) u1) })
    )
    (var-set package-id-nonce new-id)
    (ok new-id)
  )
)

;; Update package status
(define-public (update-package-status (package-id uint) (new-status uint) (location (string-ascii 100)))
  (let
    (
      (package-info (unwrap! (map-get? packages { package-id: package-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get owner package-info)) (is-eq tx-sender contract-owner)) err-unauthorized)
    (asserts! (or (is-eq new-status status-available) 
                  (is-eq new-status status-in-use)
                  (is-eq new-status status-returned)
                  (is-eq new-status status-damaged)
                  (is-eq new-status status-retired)) err-invalid-status)
    (map-set packages
      { package-id: package-id }
      (merge package-info {
        status: new-status,
        last-updated: stacks-block-height,
        location: location
      })
    )
    (if (is-eq new-status status-in-use)
      (var-set total-packages-circulated (+ (var-get total-packages-circulated) u1))
      true
    )
    (ok true)
  )
)

;; Process package return
(define-public (process-return (package-id uint) (condition-score uint) (location (string-ascii 100)))
  (let
    (
      (package-info (unwrap! (map-get? packages { package-id: package-id }) err-not-found))
      (participant-info (unwrap! (map-get? participants { participant: tx-sender }) err-unauthorized))
      (return-id (+ (var-get total-returns) u1))
      (reward (calculate-reward condition-score))
      (current-balance (get balance (get-incentive-balance tx-sender)))
    )
    ;; Update package status
    (map-set packages
      { package-id: package-id }
      (merge package-info {
        status: status-returned,
        last-updated: stacks-block-height,
        circulation-count: (+ (get circulation-count package-info) u1),
        condition-score: condition-score,
        location: location
      })
    )
    ;; Record the return
    (map-set return-records
      { return-id: return-id }
      {
        package-id: package-id,
        participant: tx-sender,
        returned-at: stacks-block-height,
        condition-score: condition-score,
        reward-amount: reward,
        location: location
      }
    )
    ;; Update participant stats
    (map-set participants
      { participant: tx-sender }
      (merge participant-info {
        total-returns: (+ (get total-returns participant-info) u1),
        total-rewards: (+ (get total-rewards participant-info) reward),
        reputation-score: (min (+ (get reputation-score participant-info) u10) u1000)
      })
    )
    ;; Credit incentive balance
    (map-set incentive-balances
      { participant: tx-sender }
      { balance: (+ current-balance reward) }
    )
    ;; Update global counters
    (var-set total-returns return-id)
    (var-set total-waste-reduced (+ (var-get total-waste-reduced) u1000))
    (ok return-id)
  )
)

;; Redeem incentive rewards
(define-public (redeem-rewards (amount uint))
  (let
    (
      (current-balance (get balance (get-incentive-balance tx-sender)))
    )
    (asserts! (>= current-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    (map-set incentive-balances
      { participant: tx-sender }
      { balance: (- current-balance amount) }
    )
    (ok amount)
  )
)

;; Verify participant
(define-public (verify-participant (participant principal))
  (let
    (
      (participant-info (unwrap! (map-get? participants { participant: participant }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set participants
      { participant: participant }
      (merge participant-info { is-verified: true })
    )
    (ok true)
  )
)

;; Update base reward amount
(define-public (set-base-reward (new-amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set base-reward-amount new-amount)
    (ok true)
  )
)

;; Add educational content
(define-public (add-educational-content (content-id uint) (title (string-ascii 100)) (content-type (string-ascii 20)))
  (begin
    (asserts! (is-none (map-get? educational-content { content-id: content-id })) err-already-exists)
    (map-set educational-content
      { content-id: content-id }
      {
        title: title,
        content-type: content-type,
        created-by: tx-sender,
        created-at: stacks-block-height,
        view-count: u0
      }
    )
    (ok true)
  )
)

;; Increment content view count
(define-public (increment-content-views (content-id uint))
  (let
    (
      (content-info (unwrap! (map-get? educational-content { content-id: content-id }) err-not-found))
    )
    (map-set educational-content
      { content-id: content-id }
      (merge content-info { view-count: (+ (get view-count content-info) u1) })
    )
    (ok true)
  )
)

;; Record waste metrics
(define-public (record-waste-metrics (metric-id uint) (packages-reused uint) (waste-diverted-grams uint) (carbon-offset-kg uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set waste-metrics
      { metric-id: metric-id }
      {
        timestamp: stacks-block-height,
        packages-reused: packages-reused,
        waste-diverted-grams: waste-diverted-grams,
        carbon-offset-kg: carbon-offset-kg
      }
    )
    (ok true)
  )
)

;; Private functions

(define-private (calculate-reward (condition-score uint))
  (let
    (
      (base-reward (var-get base-reward-amount))
    )
    ;; Reward is proportional to condition score
    ;; Perfect condition (100) gets full reward, lower conditions get proportionally less
    (/ (* base-reward condition-score) u100)
  )
)

(define-private (min (a uint) (b uint))
  (if (< a b) a b)
)

;; title: packaging-circulation-manager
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

