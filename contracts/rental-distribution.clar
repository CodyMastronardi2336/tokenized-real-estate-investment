;; Rental Distribution Contract
;; Automates rental income collection and distribution to token holders

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_NOT_FOUND (err u201))
(define-constant ERR_INVALID_AMOUNT (err u202))
(define-constant ERR_INSUFFICIENT_BALANCE (err u203))
(define-constant ERR_PROPERTY_NOT_ACTIVE (err u204))
(define-constant ERR_PROPOSAL_NOT_ACTIVE (err u205))
(define-constant ERR_ALREADY_VOTED (err u206))
(define-constant ERR_INSUFFICIENT_VOTING_POWER (err u207))
(define-constant ERR_VOTING_ENDED (err u208))
(define-constant ERR_QUORUM_NOT_REACHED (err u209))

;; Voting constants
(define-constant MIN_VOTING_PERIOD u1000) ;; blocks
(define-constant QUORUM_THRESHOLD u51) ;; 51% of tokens

;; Data Variables
(define-data-var next-proposal-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var management-fee-rate uint u5) ;; 5% management fee

;; Data Maps
(define-map property-rental-info
  { property-id: uint }
  {
    monthly-rent: uint,
    last-collection: uint,
    total-collected: uint,
    total-distributed: uint,
    expenses-paid: uint,
    is-active: bool
  }
)

(define-map rental-collections
  { property-id: uint, collection-id: uint }
  {
    amount: uint,
    collected-at: uint,
    distributed: bool,
    collection-type: (string-ascii 20)
  }
)

(define-map property-expenses
  { property-id: uint, expense-id: uint }
  {
    amount: uint,
    expense-type: (string-ascii 50),
    description: (string-ascii 256),
    paid-at: uint,
    approved: bool
  }
)

(define-map user-distributions
  { user: principal, property-id: uint, period: uint }
  {
    amount: uint,
    claimed: bool,
    distribution-date: uint
  }
)

(define-map governance-proposals
  { proposal-id: uint }
  {
    property-id: uint,
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposal-type: (string-ascii 30),
    amount-requested: uint,
    votes-for: uint,
    votes-against: uint,
    voting-ends: uint,
    executed: bool,
    is-active: bool
  }
)

(define-map user-votes
  { user: principal, proposal-id: uint }
  {
    vote: bool,
    voting-power: uint,
    voted-at: uint
  }
)

(define-map property-performance
  { property-id: uint, period: uint }
  {
    total-income: uint,
    total-expenses: uint,
    net-income: uint,
    occupancy-rate: uint,
    period-start: uint,
    period-end: uint
  }
)

(define-map collection-counters
  { property-id: uint }
  { next-collection-id: uint, next-expense-id: uint }
)

;; Read-only functions
(define-read-only (get-property-rental-info (property-id uint))
  (map-get? property-rental-info { property-id: property-id })
)

(define-read-only (get-rental-collection (property-id uint) (collection-id uint))
  (map-get? rental-collections { property-id: property-id, collection-id: collection-id })
)

(define-read-only (get-property-expense (property-id uint) (expense-id uint))
  (map-get? property-expenses { property-id: property-id, expense-id: expense-id })
)

(define-read-only (get-user-distribution (user principal) (property-id uint) (period uint))
  (map-get? user-distributions { user: user, property-id: property-id, period: period })
)

(define-read-only (get-governance-proposal (proposal-id uint))
  (map-get? governance-proposals { proposal-id: proposal-id })
)

(define-read-only (get-user-vote (user principal) (proposal-id uint))
  (map-get? user-votes { user: user, proposal-id: proposal-id })
)

(define-read-only (get-property-performance (property-id uint) (period uint))
  (map-get? property-performance { property-id: property-id, period: period })
)

(define-read-only (get-management-fee-rate)
  (var-get management-fee-rate)
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

(define-read-only (get-next-proposal-id)
  (var-get next-proposal-id)
)

;; Private functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (get-collection-counter (property-id uint))
  (default-to { next-collection-id: u1, next-expense-id: u1 }
    (map-get? collection-counters { property-id: property-id })
  )
)

(define-private (increment-collection-counter (property-id uint))
  (let (
    (current-counter (get-collection-counter property-id))
    (new-collection-id (get next-collection-id current-counter))
  )
    (map-set collection-counters
      { property-id: property-id }
      (merge current-counter { next-collection-id: (+ new-collection-id u1) })
    )
    new-collection-id
  )
)

(define-private (increment-expense-counter (property-id uint))
  (let (
    (current-counter (get-collection-counter property-id))
    (new-expense-id (get next-expense-id current-counter))
  )
    (map-set collection-counters
      { property-id: property-id }
      (merge current-counter { next-expense-id: (+ new-expense-id u1) })
    )
    new-expense-id
  )
)

(define-private (calculate-management-fee (amount uint))
  (/ (* amount (var-get management-fee-rate)) u100)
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

(define-public (set-management-fee-rate (new-rate uint))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (asserts! (<= new-rate u20) ERR_INVALID_AMOUNT) ;; Max 20%
    (var-set management-fee-rate new-rate)
    (ok true)
  )
)

(define-public (initialize-property-rental (property-id uint) (monthly-rent uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (> monthly-rent u0) ERR_INVALID_AMOUNT)
    (asserts! (is-none (get-property-rental-info property-id)) ERR_UNAUTHORIZED)
    
    (map-set property-rental-info
      { property-id: property-id }
      {
        monthly-rent: monthly-rent,
        last-collection: u0,
        total-collected: u0,
        total-distributed: u0,
        expenses-paid: u0,
        is-active: true
      }
    )
    (ok true)
  )
)

(define-public (collect-rent (property-id uint) (amount uint))
  (let (
    (rental-info (unwrap! (get-property-rental-info property-id) ERR_NOT_FOUND))
    (collection-id (increment-collection-counter property-id))
  )
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (get is-active rental-info) ERR_PROPERTY_NOT_ACTIVE)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    ;; Record collection
    (map-set rental-collections
      { property-id: property-id, collection-id: collection-id }
      {
        amount: amount,
        collected-at: stacks-block-height,
        distributed: false,
        collection-type: "rent"
      }
    )
    
    ;; Update rental info
    (map-set property-rental-info
      { property-id: property-id }
      (merge rental-info {
        total-collected: (+ (get total-collected rental-info) amount),
        last-collection: stacks-block-height
      })
    )
    
    (ok collection-id)
  )
)

(define-public (record-expense 
  (property-id uint) 
  (amount uint) 
  (expense-type (string-ascii 50)) 
  (description (string-ascii 256))
)
  (let (
    (rental-info (unwrap! (get-property-rental-info property-id) ERR_NOT_FOUND))
    (expense-id (increment-expense-counter property-id))
  )
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    (map-set property-expenses
      { property-id: property-id, expense-id: expense-id }
      {
        amount: amount,
        expense-type: expense-type,
        description: description,
        paid-at: stacks-block-height,
        approved: false
      }
    )
    
    (ok expense-id)
  )
)

(define-public (approve-expense (property-id uint) (expense-id uint))
  (let (
    (expense (unwrap! (get-property-expense property-id expense-id) ERR_NOT_FOUND))
    (rental-info (unwrap! (get-property-rental-info property-id) ERR_NOT_FOUND))
  )
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (asserts! (not (get approved expense)) ERR_UNAUTHORIZED)
    
    ;; Approve expense
    (map-set property-expenses
      { property-id: property-id, expense-id: expense-id }
      (merge expense { approved: true })
    )
    
    ;; Update rental info with expense
    (map-set property-rental-info
      { property-id: property-id }
      (merge rental-info {
        expenses-paid: (+ (get expenses-paid rental-info) (get amount expense))
      })
    )
    
    (ok true)
  )
)

(define-public (create-governance-proposal 
  (property-id uint)
  (title (string-ascii 100))
  (description (string-ascii 500))
  (proposal-type (string-ascii 30))
  (amount-requested uint)
)
  (let (
    (proposal-id (var-get next-proposal-id))
    (voting-end (+ stacks-block-height MIN_VOTING_PERIOD))
  )
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (is-some (get-property-rental-info property-id)) ERR_NOT_FOUND)
    
    (map-set governance-proposals
      { proposal-id: proposal-id }
      {
        property-id: property-id,
        proposer: tx-sender,
        title: title,
        description: description,
        proposal-type: proposal-type,
        amount-requested: amount-requested,
        votes-for: u0,
        votes-against: u0,
        voting-ends: voting-end,
        executed: false,
        is-active: true
      }
    )
    
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (vote bool) (voting-power uint))
  (let (
    (proposal (unwrap! (get-governance-proposal proposal-id) ERR_NOT_FOUND))
  )
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (get is-active proposal) ERR_PROPOSAL_NOT_ACTIVE)
    (asserts! (< stacks-block-height (get voting-ends proposal)) ERR_VOTING_ENDED)
    (asserts! (is-none (get-user-vote tx-sender proposal-id)) ERR_ALREADY_VOTED)
    (asserts! (> voting-power u0) ERR_INSUFFICIENT_VOTING_POWER)
    
    ;; Record vote
    (map-set user-votes
      { user: tx-sender, proposal-id: proposal-id }
      {
        vote: vote,
        voting-power: voting-power,
        voted-at: stacks-block-height
      }
    )
    
    ;; Update proposal vote counts
    (if vote
      (map-set governance-proposals
        { proposal-id: proposal-id }
        (merge proposal { votes-for: (+ (get votes-for proposal) voting-power) })
      )
      (map-set governance-proposals
        { proposal-id: proposal-id }
        (merge proposal { votes-against: (+ (get votes-against proposal) voting-power) })
      )
    )
    
    (ok true)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (get-governance-proposal proposal-id) ERR_NOT_FOUND))
    (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
  )
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (asserts! (get is-active proposal) ERR_PROPOSAL_NOT_ACTIVE)
    (asserts! (>= stacks-block-height (get voting-ends proposal)) ERR_VOTING_ENDED)
    (asserts! (not (get executed proposal)) ERR_UNAUTHORIZED)
    
    ;; Check if quorum reached and majority voted yes
    (asserts! (>= total-votes u100) ERR_QUORUM_NOT_REACHED) ;; Simplified quorum check
    (asserts! (> (get votes-for proposal) (get votes-against proposal)) ERR_UNAUTHORIZED)
    
    ;; Mark as executed
    (map-set governance-proposals
      { proposal-id: proposal-id }
      (merge proposal { executed: true, is-active: false })
    )
    
    (ok true)
  )
)

(define-public (record-performance-metrics 
  (property-id uint)
  (period uint)
  (total-income uint)
  (total-expenses uint)
  (occupancy-rate uint)
)
  (let (
    (net-income (if (>= total-income total-expenses) (- total-income total-expenses) u0))
  )
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (asserts! (<= occupancy-rate u100) ERR_INVALID_AMOUNT)
    
    (map-set property-performance
      { property-id: property-id, period: period }
      {
        total-income: total-income,
        total-expenses: total-expenses,
        net-income: net-income,
        occupancy-rate: occupancy-rate,
        period-start: (- stacks-block-height u30), ;; Simplified - 30 blocks ago
        period-end: stacks-block-height
      }
    )
    
    (ok true)
  )
)

