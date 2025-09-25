;; Real Estate Property Token Contract
;; Tokenize real estate assets allowing fractional ownership and trading

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-property-not-found (err u102))
(define-constant err-insufficient-tokens (err u103))
(define-constant err-property-exists (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-insufficient-funds (err u106))
(define-constant err-transfer-failed (err u107))
(define-constant err-property-sold-out (err u108))
(define-constant err-no-tokens-owned (err u109))
(define-constant err-invalid-price (err u110))

;; Data Variables
(define-data-var property-counter uint u0)
(define-data-var total-properties uint u0)
(define-data-var platform-fee-rate uint u250) ;; 2.5% in basis points

;; Data Maps
(define-map properties
  { property-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    location: (string-ascii 200),
    property-type: (string-ascii 50),
    total-value: uint,
    total-tokens: uint,
    available-tokens: uint,
    token-price: uint,
    owner: principal,
    created-at: uint,
    is-active: bool,
    annual-yield: uint
  }
)

(define-map token-holdings
  { property-id: uint, holder: principal }
  {
    tokens-owned: uint,
    purchase-price: uint,
    purchase-date: uint,
    total-income-received: uint
  }
)

(define-map property-income
  { property-id: uint }
  {
    total-income-generated: uint,
    total-income-distributed: uint,
    last-distribution-date: uint,
    income-per-token: uint
  }
)

(define-map income-distributions
  { property-id: uint, distribution-id: uint }
  {
    amount-per-token: uint,
    distribution-date: uint,
    total-distributed: uint,
    distribution-type: (string-ascii 50)
  }
)

(define-map property-managers
  { property-id: uint }
  { manager: principal }
)

(define-map token-sales
  { property-id: uint, seller: principal }
  {
    tokens-for-sale: uint,
    price-per-token: uint,
    sale-date: uint,
    is-active: bool
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-property-manager (property-id uint))
  (match (map-get? property-managers { property-id: property-id })
    manager-info
    (is-eq tx-sender (get manager manager-info))
    false
  )
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-rate)) u10000)
)

(define-private (get-token-holdings (property-id uint) (holder principal))
  (default-to 
    { tokens-owned: u0, purchase-price: u0, purchase-date: u0, total-income-received: u0 }
    (map-get? token-holdings { property-id: property-id, holder: holder })
  )
)

(define-private (update-token-holdings (property-id uint) (holder principal) (tokens uint) (price uint))
  (let
    (
      (current-holdings (get-token-holdings property-id holder))
      (new-tokens (+ (get tokens-owned current-holdings) tokens))
      (new-total-price (+ (get purchase-price current-holdings) price))
    )
    (map-set token-holdings
      { property-id: property-id, holder: holder }
      (merge current-holdings {
        tokens-owned: new-tokens,
        purchase-price: new-total-price,
        purchase-date: stacks-block-height
      })
    )
  )
)

;; Public Functions

;; Register a new property for tokenization
(define-public (register-property 
  (name (string-ascii 100))
  (description (string-ascii 500))
  (location (string-ascii 200))
  (property-type (string-ascii 50))
  (total-value uint)
  (total-tokens uint)
  (annual-yield uint)
)
  (let
    (
      (property-id (+ (var-get property-counter) u1))
      (token-price (/ total-value total-tokens))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> total-value u0) err-invalid-amount)
    (asserts! (> total-tokens u0) err-invalid-amount)
    (asserts! (<= annual-yield u10000) err-invalid-amount) ;; Max 100% yield
    
    (var-set property-counter property-id)
    (var-set total-properties (+ (var-get total-properties) u1))
    
    (map-set properties
      { property-id: property-id }
      {
        name: name,
        description: description,
        location: location,
        property-type: property-type,
        total-value: total-value,
        total-tokens: total-tokens,
        available-tokens: total-tokens,
        token-price: token-price,
        owner: tx-sender,
        created-at: stacks-block-height,
        is-active: true,
        annual-yield: annual-yield
      }
    )
    
    (map-set property-income
      { property-id: property-id }
      {
        total-income-generated: u0,
        total-income-distributed: u0,
        last-distribution-date: u0,
        income-per-token: u0
      }
    )
    
    (map-set property-managers
      { property-id: property-id }
      { manager: tx-sender }
    )
    
    (ok property-id)
  )
)

;; Purchase property tokens
(define-public (purchase-tokens (property-id uint) (token-amount uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-property-not-found))
      (total-cost (* (get token-price property) token-amount))
      (platform-fee (calculate-platform-fee total-cost))
      (net-amount (- total-cost platform-fee))
    )
    (asserts! (get is-active property) err-property-not-found)
    (asserts! (>= (get available-tokens property) token-amount) err-insufficient-tokens)
    (asserts! (> token-amount u0) err-invalid-amount)
    
    ;; Transfer payment (simulated - in real implementation would use STX transfer)
    ;; (try! (stx-transfer? total-cost tx-sender (get owner property)))
    
    ;; Update property availability
    (map-set properties
      { property-id: property-id }
      (merge property {
        available-tokens: (- (get available-tokens property) token-amount)
      })
    )
    
    ;; Update token holdings
    (update-token-holdings property-id tx-sender token-amount total-cost)
    
    (ok true)
  )
)

;; Distribute income to token holders
(define-public (distribute-income (property-id uint) (income-amount uint) (distribution-type (string-ascii 50)))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-property-not-found))
      (sold-tokens (- (get total-tokens property) (get available-tokens property)))
      (income-per-token (if (> sold-tokens u0) (/ income-amount sold-tokens) u0))
      (current-income (default-to 
        { total-income-generated: u0, total-income-distributed: u0, last-distribution-date: u0, income-per-token: u0 }
        (map-get? property-income { property-id: property-id })
      ))
    )
    (asserts! (or (is-property-manager property-id) (is-contract-owner)) err-unauthorized)
    (asserts! (> income-amount u0) err-invalid-amount)
    (asserts! (> sold-tokens u0) err-insufficient-tokens)
    
    ;; Update property income tracking
    (map-set property-income
      { property-id: property-id }
      {
        total-income-generated: (+ (get total-income-generated current-income) income-amount),
        total-income-distributed: (+ (get total-income-distributed current-income) income-amount),
        last-distribution-date: stacks-block-height,
        income-per-token: income-per-token
      }
    )
    
    (ok income-per-token)
  )
)

;; Transfer tokens between holders
(define-public (transfer-tokens (property-id uint) (token-amount uint) (recipient principal))
  (let
    (
      (sender-holdings (get-token-holdings property-id tx-sender))
      (recipient-holdings (get-token-holdings property-id recipient))
    )
    (asserts! (>= (get tokens-owned sender-holdings) token-amount) err-insufficient-tokens)
    (asserts! (> token-amount u0) err-invalid-amount)
    (asserts! (not (is-eq tx-sender recipient)) err-invalid-amount)
    
    ;; Update sender holdings
    (map-set token-holdings
      { property-id: property-id, holder: tx-sender }
      (merge sender-holdings {
        tokens-owned: (- (get tokens-owned sender-holdings) token-amount)
      })
    )
    
    ;; Update recipient holdings
    (map-set token-holdings
      { property-id: property-id, holder: recipient }
      (merge recipient-holdings {
        tokens-owned: (+ (get tokens-owned recipient-holdings) token-amount),
        purchase-date: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; List tokens for sale on secondary market
(define-public (list-tokens-for-sale (property-id uint) (token-amount uint) (price-per-token uint))
  (let
    (
      (holdings (get-token-holdings property-id tx-sender))
    )
    (asserts! (>= (get tokens-owned holdings) token-amount) err-insufficient-tokens)
    (asserts! (> token-amount u0) err-invalid-amount)
    (asserts! (> price-per-token u0) err-invalid-price)
    
    (map-set token-sales
      { property-id: property-id, seller: tx-sender }
      {
        tokens-for-sale: token-amount,
        price-per-token: price-per-token,
        sale-date: stacks-block-height,
        is-active: true
      }
    )
    
    (ok true)
  )
)

;; Update property manager
(define-public (set-property-manager (property-id uint) (new-manager principal))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-property-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-unauthorized)
    
    (map-set property-managers
      { property-id: property-id }
      { manager: new-manager }
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get property information
(define-read-only (get-property-info (property-id uint))
  (map-get? properties { property-id: property-id })
)

;; Get token holdings for a holder
(define-read-only (get-token-balance (property-id uint) (holder principal))
  (get tokens-owned (get-token-holdings property-id holder))
)

;; Get property income information
(define-read-only (get-property-income-info (property-id uint))
  (map-get? property-income { property-id: property-id })
)

;; Get token sale listing
(define-read-only (get-token-sale (property-id uint) (seller principal))
  (map-get? token-sales { property-id: property-id, seller: seller })
)

;; Get property manager
(define-read-only (get-property-manager (property-id uint))
  (map-get? property-managers { property-id: property-id })
)

;; Calculate potential returns
(define-read-only (calculate-potential-returns (property-id uint) (token-amount uint))
  (match (map-get? properties { property-id: property-id })
    property
    (let
      (
        (annual-income (/ (* (get total-value property) (get annual-yield property)) u10000))
        (income-per-token (/ annual-income (get total-tokens property)))
        (potential-annual-return (* income-per-token token-amount))
      )
      (ok {
        investment-amount: (* (get token-price property) token-amount),
        potential-annual-return: potential-annual-return,
        yield-percentage: (get annual-yield property)
      })
    )
    err-property-not-found
  )
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-properties: (var-get total-properties),
    property-counter: (var-get property-counter),
    platform-fee-rate: (var-get platform-fee-rate)
  }
)

;; Get ownership percentage
(define-read-only (get-ownership-percentage (property-id uint) (holder principal))
  (match (map-get? properties { property-id: property-id })
    property
    (let
      (
        (tokens-owned (get-token-balance property-id holder))
        (total-tokens (get total-tokens property))
        (percentage (if (> total-tokens u0) (/ (* tokens-owned u10000) total-tokens) u0))
      )
      (ok percentage) ;; Returns percentage in basis points (10000 = 100%)
    )
    err-property-not-found
  )
)

;; title: property-token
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

