;; Power Network Control System
;; Manages electricity generation, usage, transactions, and network equilibrium

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-insufficient-power (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-inactive (err u106))
(define-constant err-insufficient-balance (err u107))
(define-constant err-invalid-input (err u108))

;; Data Variables
(define-data-var network-administrator principal contract-owner)
(define-data-var baseline-power-rate uint u100)
(define-data-var maximum-network-capacity uint u1000000)
(define-data-var active-network-demand uint u0)
(define-data-var crisis-state bool false)

;; Data Maps
(define-map electricity-generators
    principal
    {
        capacity: uint,
        current-production: uint,
        total-produced: uint,
        energy-type: (string-ascii 20),
        active: bool,
        reputation-score: uint
    }
)

(define-map electricity-users
    principal
    {
        consumption-limit: uint,
        total-consumed: uint,
        current-usage: uint,
        balance: uint,
        active: bool
    }
)

(define-map power-reserves
    principal
    {
        capacity: uint,
        stored-amount: uint,
        charge-rate: uint,
        discharge-rate: uint
    }
)

(define-map power-transactions
    uint
    {
        seller: principal,
        buyer: principal,
        amount: uint,
        price: uint,
        timestamp: uint,
        completed: bool
    }
)

(define-map network-analytics
    uint
    {
        timestamp: uint,
        total-production: uint,
        total-consumption: uint,
        peak-load: uint,
        efficiency-rating: uint
    }
)

(define-data-var transaction-counter uint u0)
(define-data-var analytics-counter uint u0)

;; Read-only functions
(define-read-only (get-generator-info (generator principal))
    (ok (map-get? electricity-generators generator))
)

(define-read-only (get-user-info (user principal))
    (ok (map-get? electricity-users user))
)

(define-read-only (get-reserve-info (reserve principal))
    (ok (map-get? power-reserves reserve))
)

(define-read-only (get-transaction-info (transaction-id uint))
    (ok (map-get? power-transactions transaction-id))
)

(define-read-only (get-network-status)
    (ok {
        operator: (var-get network-administrator),
        capacity: (var-get maximum-network-capacity),
        current-load: (var-get active-network-demand),
        base-price: (var-get baseline-power-rate),
        emergency: (var-get crisis-state),
        utilization: (/ (* (var-get active-network-demand) u100) (var-get maximum-network-capacity))
    })
)

(define-read-only (get-dynamic-rate)
    (let ((demand (var-get active-network-demand))
          (capacity (var-get maximum-network-capacity))
          (base-rate (var-get baseline-power-rate)))
        (if (var-get crisis-state)
            (ok (* base-rate u3))
            (ok (+ base-rate (/ (* base-rate demand) (* capacity u2))))
        )
    )
)

(define-read-only (get-analytics (analytics-id uint))
    (ok (map-get? network-analytics analytics-id))
)

;; Public functions - Registration
(define-public (register-generator (capacity uint) (power-source (string-ascii 20)))
    (let ((validated-source (if (is-eq power-source "solar") "solar"
                           (if (is-eq power-source "wind") "wind"
                           (if (is-eq power-source "hydro") "hydro"
                           (if (is-eq power-source "nuclear") "nuclear"
                           (if (is-eq power-source "geothermal") "geothermal"
                           (if (is-eq power-source "biomass") "biomass"
                           (if (is-eq power-source "natural-gas") "natural-gas"
                           "solar")))))))))
        (asserts! (> capacity u0) err-invalid-amount)
        (asserts! (is-none (map-get? electricity-generators tx-sender)) err-already-exists)
        (ok (map-set electricity-generators tx-sender {
            capacity: capacity,
            current-production: u0,
            total-produced: u0,
            energy-type: validated-source,
            active: true,
            reputation-score: u100
        }))
    )
)

(define-public (register-user (usage-limit uint))
    (begin
        (asserts! (> usage-limit u0) err-invalid-amount)
        (asserts! (is-none (map-get? electricity-users tx-sender)) err-already-exists)
        (ok (map-set electricity-users tx-sender {
            consumption-limit: usage-limit,
            total-consumed: u0,
            current-usage: u0,
            balance: u0,
            active: true
        }))
    )
)

(define-public (register-reserve (capacity uint) (charge-rate uint) (discharge-rate uint))
    (begin
        (asserts! (and (> capacity u0) (> charge-rate u0) (> discharge-rate u0)) err-invalid-amount)
        (ok (map-set power-reserves tx-sender {
            capacity: capacity,
            stored-amount: u0,
            charge-rate: charge-rate,
            discharge-rate: discharge-rate
        }))
    )
)

;; Electricity generation and usage
(define-public (report-generation (amount uint))
    (let ((generator (unwrap! (map-get? electricity-generators tx-sender) err-not-found)))
        (asserts! (get active generator) err-inactive)
        (asserts! (<= amount (get capacity generator)) err-invalid-amount)
        (map-set electricity-generators tx-sender (merge generator {
            current-production: amount,
            total-produced: (+ (get total-produced generator) amount)
        }))
        (var-set active-network-demand (+ (var-get active-network-demand) amount))
        (ok true)
    )
)

(define-public (use-power (amount uint))
    (let ((user (unwrap! (map-get? electricity-users tx-sender) err-not-found))
          (rate (unwrap-panic (get-dynamic-rate)))
          (cost (* amount rate)))
        (asserts! (get active user) err-inactive)
        (asserts! (<= amount (get consumption-limit user)) err-invalid-amount)
        (asserts! (>= (get balance user) cost) err-insufficient-balance)
        (asserts! (>= (var-get active-network-demand) amount) err-insufficient-power)
        (map-set electricity-users tx-sender (merge user {
            current-usage: amount,
            total-consumed: (+ (get total-consumed user) amount),
            balance: (- (get balance user) cost)
        }))
        (var-set active-network-demand (- (var-get active-network-demand) amount))
        (ok true)
    )
)

;; Reserve operations
(define-public (charge-reserve (amount uint))
    (let ((reserve (unwrap! (map-get? power-reserves tx-sender) err-not-found)))
        (asserts! (<= amount (get charge-rate reserve)) err-invalid-amount)
        (asserts! (<= (+ (get stored-amount reserve) amount) (get capacity reserve)) err-invalid-amount)
        (asserts! (>= (var-get active-network-demand) amount) err-insufficient-power)
        (map-set power-reserves tx-sender (merge reserve {
            stored-amount: (+ (get stored-amount reserve) amount)
        }))
        (var-set active-network-demand (- (var-get active-network-demand) amount))
        (ok true)
    )
)

(define-public (discharge-reserve (amount uint))
    (let ((reserve (unwrap! (map-get? power-reserves tx-sender) err-not-found)))
        (asserts! (<= amount (get discharge-rate reserve)) err-invalid-amount)
        (asserts! (>= (get stored-amount reserve) amount) err-insufficient-power)
        (map-set power-reserves tx-sender (merge reserve {
            stored-amount: (- (get stored-amount reserve) amount)
        }))
        (var-set active-network-demand (+ (var-get active-network-demand) amount))
        (ok true)
    )
)

;; Power transactions
(define-public (create-transaction (buyer principal) (amount uint) (price uint))
    (let ((generator (unwrap! (map-get? electricity-generators tx-sender) err-not-found))
          (buyer-data (unwrap! (map-get? electricity-users buyer) err-not-found))
          (transaction-id (var-get transaction-counter)))
        (asserts! (get active generator) err-inactive)
        (asserts! (get active buyer-data) err-inactive)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (> price u0) err-invalid-amount)
        (asserts! (>= (get current-production generator) amount) err-insufficient-power)
        (map-set power-transactions transaction-id {
            seller: tx-sender,
            buyer: buyer,
            amount: amount,
            price: price,
            timestamp: block-height,
            completed: false
        })
        (var-set transaction-counter (+ transaction-id u1))
        (ok transaction-id)
    )
)

(define-public (complete-transaction (transaction-id uint))
    (let ((transaction (unwrap! (map-get? power-transactions transaction-id) err-not-found))
          (user (unwrap! (map-get? electricity-users tx-sender) err-not-found)))
        (asserts! (is-eq tx-sender (get buyer transaction)) err-unauthorized)
        (asserts! (not (get completed transaction)) err-already-exists)
        (asserts! (>= (get balance user) (get price transaction)) err-insufficient-balance)
        (map-set electricity-users tx-sender (merge user {
            balance: (- (get balance user) (get price transaction))
        }))
        (map-set power-transactions transaction-id (merge transaction {completed: true}))
        (ok true)
    )
)

;; Admin functions
(define-public (add-user-balance (target-user principal) (amount uint))
    (let ((user-data (unwrap! (map-get? electricity-users target-user) err-not-found))
          (validated-amount (if (and (> amount u0) (<= amount u1000000)) amount u0)))
        (asserts! (> validated-amount u0) err-invalid-amount)
        (map-set electricity-users target-user (merge user-data {
            balance: (+ (get balance user-data) validated-amount)
        }))
        (ok true)
    )
)

(define-public (set-baseline-rate (new-rate uint))
    (begin
        (asserts! (is-eq tx-sender (var-get network-administrator)) err-owner-only)
        (asserts! (> new-rate u0) err-invalid-amount)
        (ok (var-set baseline-power-rate new-rate))
    )
)

(define-public (toggle-crisis-state)
    (begin
        (asserts! (is-eq tx-sender (var-get network-administrator)) err-owner-only)
        (ok (var-set crisis-state (not (var-get crisis-state))))
    )
)

(define-public (record-analytics (prod uint) (cons uint) (peak-demand uint) (eff uint))
    (let ((analytics-id (var-get analytics-counter))
          (validated-eff (if (<= eff u100) eff u100))
          (validated-peak (if (<= peak-demand (var-get maximum-network-capacity)) peak-demand u0))
          (validated-prod prod)
          (validated-cons cons))
        (asserts! (is-eq tx-sender (var-get network-administrator)) err-owner-only)
        (map-set network-analytics analytics-id {
            timestamp: block-height,
            total-production: validated-prod,
            total-consumption: validated-cons,
            peak-load: validated-peak,
            efficiency-rating: validated-eff
        })
        (var-set analytics-counter (+ analytics-id u1))
        (ok analytics-id)
    )
)

(define-public (update-generator-reputation (target-generator principal) (new-score uint))
    (let ((generator-data (unwrap! (map-get? electricity-generators target-generator) err-not-found))
          (validated-score (if (<= new-score u100) new-score u100)))
        (asserts! (is-eq tx-sender (var-get network-administrator)) err-owner-only)
        (map-set electricity-generators target-generator (merge generator-data {
            reputation-score: validated-score
        }))
        (ok true)
    )
)

(define-public (deactivate-participant (target principal) (is-generator bool))
    (begin
        (asserts! (is-eq tx-sender (var-get network-administrator)) err-owner-only)
        (if is-generator
            (let ((generator (unwrap! (map-get? electricity-generators target) err-not-found)))
                (map-set electricity-generators target (merge generator {active: false}))
                (ok true))
            (let ((user (unwrap! (map-get? electricity-users target) err-not-found)))
                (map-set electricity-users target (merge user {active: false}))
                (ok true)) 
        )
    )
)