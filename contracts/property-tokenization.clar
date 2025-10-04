;; Property Tokenization Contract
;; Handles real estate asset tokenization with legal compliance and ownership registration

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INSUFFICIENT_TOKENS (err u103))
(define-constant ERR_INVALID_AMOUNT (err u104))
(define-constant ERR_PROPERTY_NOT_ACTIVE (err u105))
(define-constant ERR_INVALID_PRICE (err u106))
(define-constant ERR_TRANSFER_FAILED (err u107))

;; Data Variables
(define-data-var next-property-id uint u1)
(define-data-var next-token-id uint u1)
(define-data-var contract-paused bool false)

;; Data Maps
(define-map properties
  { property-id: uint }
  {
    owner: principal,
    address: (string-ascii 256),
    total-tokens: uint,
    available-tokens: uint,
    price-per-token: uint,
    valuation: uint,
    created-at: uint,
    is-active: bool,
    legal-docs-hash: (string-ascii 64),
    property-type: (string-ascii 50)
  }
)

(define-map property-tokens
  { token-id: uint }
  {
    property-id: uint,
    owner: principal,
    amount: uint,
    purchase-price: uint,
    created-at: uint
  }
)

(define-map user-property-balances
  { user: principal, property-id: uint }
  { balance: uint }
)

(define-map property-valuations
  { property-id: uint, oracle: (string-ascii 50) }
  { valuation: uint, updated-at: uint }
)

(define-map authorized-oracles
  { oracle: (string-ascii 50) }
  { is-active: bool, added-at: uint }
)

(define-map property-documents
  { property-id: uint, doc-type: (string-ascii 50) }
  { hash: (string-ascii 64), uploaded-at: uint, verified: bool }
)

;; Read-only functions
(define-read-only (get-property (property-id uint))
  (map-get? properties { property-id: property-id })
)

(define-read-only (get-property-token (token-id uint))
  (map-get? property-tokens { token-id: token-id })
)

(define-read-only (get-user-balance (user principal) (property-id uint))
  (default-to { balance: u0 }
    (map-get? user-property-balances { user: user, property-id: property-id })
  )
)

(define-read-only (get-property-valuation (property-id uint) (oracle (string-ascii 50)))
  (map-get? property-valuations { property-id: property-id, oracle: oracle })
)

(define-read-only (get-next-property-id)
  (var-get next-property-id)
)

(define-read-only (get-next-token-id)
  (var-get next-token-id)
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

(define-read-only (is-oracle-authorized (oracle (string-ascii 50)))
  (match (map-get? authorized-oracles { oracle: oracle })
    oracle-info (get is-active oracle-info)
    false
  )
)

;; Private functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (update-user-balance (user principal) (property-id uint) (amount uint))
  (let (
    (current-balance (get balance (get-user-balance user property-id)))
    (new-balance (+ current-balance amount))
  )
    (map-set user-property-balances
      { user: user, property-id: property-id }
      { balance: new-balance }
    )
  )
)

(define-private (transfer-user-balance (from principal) (to principal) (property-id uint) (amount uint))
  (let (
    (from-balance (get balance (get-user-balance from property-id)))
    (to-balance (get balance (get-user-balance to property-id)))
  )
    (if (>= from-balance amount)
      (begin
        (map-set user-property-balances
          { user: from, property-id: property-id }
          { balance: (- from-balance amount) }
        )
        (map-set user-property-balances
          { user: to, property-id: property-id }
          { balance: (+ to-balance amount) }
        )
        (ok true)
      )
      ERR_INSUFFICIENT_TOKENS
    )
  )
)

;; Public functions
(define-public (pause-contract)
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (unpause-contract)
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (var-set contract-paused false)
    (ok true)
  )
)

(define-public (add-authorized-oracle (oracle (string-ascii 50)))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (map-set authorized-oracles
      { oracle: oracle }
      { is-active: true, added-at: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (register-property 
  (address (string-ascii 256))
  (total-tokens uint)
  (price-per-token uint)
  (initial-valuation uint)
  (legal-docs-hash (string-ascii 64))
  (property-type (string-ascii 50))
)
  (let (
    (property-id (var-get next-property-id))
  )
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (> total-tokens u0) ERR_INVALID_AMOUNT)
    (asserts! (> price-per-token u0) ERR_INVALID_PRICE)
    (asserts! (> initial-valuation u0) ERR_INVALID_PRICE)
    
    (map-set properties
      { property-id: property-id }
      {
        owner: tx-sender,
        address: address,
        total-tokens: total-tokens,
        available-tokens: total-tokens,
        price-per-token: price-per-token,
        valuation: initial-valuation,
        created-at: stacks-block-height,
        is-active: true,
        legal-docs-hash: legal-docs-hash,
        property-type: property-type
      }
    )
    
    (var-set next-property-id (+ property-id u1))
    (ok property-id)
  )
)

(define-public (purchase-tokens (property-id uint) (token-amount uint))
  (let (
    (property (unwrap! (get-property property-id) ERR_NOT_FOUND))
    (total-cost (* token-amount (get price-per-token property)))
    (token-id (var-get next-token-id))
  )
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (get is-active property) ERR_PROPERTY_NOT_ACTIVE)
    (asserts! (>= (get available-tokens property) token-amount) ERR_INSUFFICIENT_TOKENS)
    (asserts! (> token-amount u0) ERR_INVALID_AMOUNT)
    
    ;; Update property available tokens
    (map-set properties
      { property-id: property-id }
      (merge property { available-tokens: (- (get available-tokens property) token-amount) })
    )
    
    ;; Create token record
    (map-set property-tokens
      { token-id: token-id }
      {
        property-id: property-id,
        owner: tx-sender,
        amount: token-amount,
        purchase-price: total-cost,
        created-at: stacks-block-height
      }
    )
    
    ;; Update user balance
    (update-user-balance tx-sender property-id token-amount)
    
    (var-set next-token-id (+ token-id u1))
    (ok token-id)
  )
)

(define-public (transfer-tokens (property-id uint) (amount uint) (recipient principal))
  (begin
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (not (is-eq tx-sender recipient)) ERR_UNAUTHORIZED)
    
    (unwrap! (transfer-user-balance tx-sender recipient property-id amount) ERR_TRANSFER_FAILED)
    (ok true)
  )
)

(define-public (update-property-valuation (property-id uint) (oracle (string-ascii 50)) (new-valuation uint))
  (begin
    (asserts! (is-oracle-authorized oracle) ERR_UNAUTHORIZED)
    (asserts! (is-some (get-property property-id)) ERR_NOT_FOUND)
    (asserts! (> new-valuation u0) ERR_INVALID_PRICE)
    
    (map-set property-valuations
      { property-id: property-id, oracle: oracle }
      { valuation: new-valuation, updated-at: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (upload-property-document 
  (property-id uint) 
  (doc-type (string-ascii 50)) 
  (doc-hash (string-ascii 64))
)
  (let (
    (property (unwrap! (get-property property-id) ERR_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (get owner property)) ERR_UNAUTHORIZED)
    
    (map-set property-documents
      { property-id: property-id, doc-type: doc-type }
      { hash: doc-hash, uploaded-at: stacks-block-height, verified: false }
    )
    (ok true)
  )
)

(define-public (verify-property-document (property-id uint) (doc-type (string-ascii 50)))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? property-documents { property-id: property-id, doc-type: doc-type })) ERR_NOT_FOUND)
    
    (map-set property-documents
      { property-id: property-id, doc-type: doc-type }
      (merge 
        (unwrap-panic (map-get? property-documents { property-id: property-id, doc-type: doc-type }))
        { verified: true }
      )
    )
    (ok true)
  )
)

