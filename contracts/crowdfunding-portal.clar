;; Cross-Border Crowdfunding Portal Smart Contract
;; A decentralized platform for global fundraising with transparency

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-campaign-expired (err u105))
(define-constant err-campaign-not-expired (err u106))
(define-constant err-goal-not-met (err u107))
(define-constant err-goal-already-met (err u108))
(define-constant err-campaign-active (err u109))
(define-constant err-invalid-deadline (err u110))
(define-constant err-no-contribution (err u111))
(define-constant err-already-withdrawn (err u112))
(define-constant err-already-refunded (err u113))
(define-constant err-invalid-status (err u114))
(define-constant err-below-minimum (err u115))
(define-constant err-above-maximum (err u116))

(define-constant platform-fee-percentage u2) ;; 2% platform fee

;; Data Variables
(define-data-var campaign-counter uint u0)
(define-data-var total-funds-raised uint u0)
(define-data-var total-campaigns-created uint u0)
(define-data-var platform-revenue uint u0)

;; Campaign Status
(define-constant status-active u1)
(define-constant status-successful u2)
(define-constant status-failed u3)
(define-constant status-withdrawn u4)

;; Data Maps
(define-map campaigns
  { campaign-id: uint }
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    funding-goal: uint,
    deadline: uint,
    total-raised: uint,
    contributor-count: uint,
    status: uint,
    created-at: uint,
    minimum-contribution: uint,
    maximum-contribution: uint,
    withdrawn: bool,
    category: (string-ascii 50)
  }
)

(define-map contributions
  { campaign-id: uint, contributor: principal }
  {
    amount: uint,
    contributed-at: uint,
    refunded: bool
  }
)

(define-map campaign-milestones
  { campaign-id: uint, milestone-id: uint }
  {
    description: (string-ascii 200),
    completed: bool,
    completed-at: uint
  }
)

(define-map contributor-campaigns
  { contributor: principal, campaign-id: uint }
  { participated: bool }
)

(define-map creator-campaign-count
  { creator: principal }
  { count: uint }
)

(define-map campaign-updates
  { campaign-id: uint, update-id: uint }
  {
    message: (string-ascii 300),
    posted-at: uint
  }
)

;; Read-Only Functions

(define-read-only (get-campaign-details (campaign-id uint))
  (map-get? campaigns { campaign-id: campaign-id })
)

(define-read-only (get-contribution (campaign-id uint) (contributor principal))
  (map-get? contributions { campaign-id: campaign-id, contributor: contributor })
)

(define-read-only (get-campaign-statistics (campaign-id uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    campaign (ok {
      total-raised: (get total-raised campaign),
      funding-goal: (get funding-goal campaign),
      contributor-count: (get contributor-count campaign),
      percentage-funded: (/ (* (get total-raised campaign) u100) (get funding-goal campaign)),
      status: (get status campaign),
      deadline: (get deadline campaign)
    })
    err-not-found
  )
)

(define-read-only (check-campaign-status (campaign-id uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    campaign (ok (get status campaign))
    err-not-found
  )
)

(define-read-only (is-campaign-expired (campaign-id uint) (current-height uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    campaign (ok (>= current-height (get deadline campaign)))
    err-not-found
  )
)

(define-read-only (is-goal-met (campaign-id uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    campaign (ok (>= (get total-raised campaign) (get funding-goal campaign)))
    err-not-found
  )
)

(define-read-only (get-total-campaigns)
  (ok (var-get campaign-counter))
)

(define-read-only (get-platform-statistics)
  (ok {
    total-campaigns: (var-get total-campaigns-created),
    total-funds-raised: (var-get total-funds-raised),
    platform-revenue: (var-get platform-revenue)
  })
)

(define-read-only (get-creator-campaign-count (creator principal))
  (default-to { count: u0 } (map-get? creator-campaign-count { creator: creator }))
)

(define-read-only (has-contributed (campaign-id uint) (contributor principal))
  (is-some (map-get? contributions { campaign-id: campaign-id, contributor: contributor }))
)

(define-read-only (get-milestone (campaign-id uint) (milestone-id uint))
  (map-get? campaign-milestones { campaign-id: campaign-id, milestone-id: milestone-id })
)

(define-read-only (get-campaign-update (campaign-id uint) (update-id uint))
  (map-get? campaign-updates { campaign-id: campaign-id, update-id: update-id })
)

;; Public Functions

(define-public (create-campaign 
    (title (string-ascii 100))
    (description (string-ascii 500))
    (funding-goal uint)
    (duration uint)
    (minimum-contribution uint)
    (maximum-contribution uint)
    (category (string-ascii 50)))
  (let
    (
      (campaign-id (+ (var-get campaign-counter) u1))
      (deadline (+ stacks-block-height duration))
      (creator tx-sender)
    )
    (asserts! (> funding-goal u0) err-invalid-amount)
    (asserts! (> duration u0) err-invalid-deadline)
    (asserts! (> minimum-contribution u0) err-invalid-amount)
    (asserts! (<= minimum-contribution maximum-contribution) err-invalid-amount)
    
    (map-set campaigns
      { campaign-id: campaign-id }
      {
        creator: creator,
        title: title,
        description: description,
        funding-goal: funding-goal,
        deadline: deadline,
        total-raised: u0,
        contributor-count: u0,
        status: status-active,
        created-at: stacks-block-height,
        minimum-contribution: minimum-contribution,
        maximum-contribution: maximum-contribution,
        withdrawn: false,
        category: category
      }
    )
    
    (var-set campaign-counter campaign-id)
    (var-set total-campaigns-created (+ (var-get total-campaigns-created) u1))
    
    (let ((current-count (get count (get-creator-campaign-count creator))))
      (map-set creator-campaign-count
        { creator: creator }
        { count: (+ current-count u1) }
      )
    )
    
    (ok campaign-id)
  )
)

(define-public (contribute-to-campaign (campaign-id uint) (amount uint))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (contributor tx-sender)
      (existing-contribution (map-get? contributions { campaign-id: campaign-id, contributor: contributor }))
      (previous-amount (match existing-contribution contrib (get amount contrib) u0))
      (new-total-contribution (+ previous-amount amount))
    )
    (asserts! (is-eq (get status campaign) status-active) err-invalid-status)
    (asserts! (< stacks-block-height (get deadline campaign)) err-campaign-expired)
    (asserts! (>= amount (get minimum-contribution campaign)) err-below-minimum)
    (asserts! (<= new-total-contribution (get maximum-contribution campaign)) err-above-maximum)
    (asserts! (> amount u0) err-invalid-amount)
    
    (try! (stx-transfer? amount contributor (as-contract tx-sender)))
    
    (let
      (
        (is-new-contributor (is-none existing-contribution))
        (new-total-raised (+ (get total-raised campaign) amount))
        (new-contributor-count (if is-new-contributor 
                                  (+ (get contributor-count campaign) u1)
                                  (get contributor-count campaign)))
      )
      (map-set campaigns
        { campaign-id: campaign-id }
        (merge campaign {
          total-raised: new-total-raised,
          contributor-count: new-contributor-count
        })
      )
      
      (map-set contributions
        { campaign-id: campaign-id, contributor: contributor }
        {
          amount: new-total-contribution,
          contributed-at: stacks-block-height,
          refunded: false
        }
      )
      
      (map-set contributor-campaigns
        { contributor: contributor, campaign-id: campaign-id }
        { participated: true }
      )
      
      (var-set total-funds-raised (+ (var-get total-funds-raised) amount))
      
      (ok true)
    )
  )
)

(define-public (finalize-campaign (campaign-id uint))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
    )
    (asserts! (is-eq (get status campaign) status-active) err-invalid-status)
    (asserts! (>= stacks-block-height (get deadline campaign)) err-campaign-not-expired)
    
    (let
      (
        (goal-reached (>= (get total-raised campaign) (get funding-goal campaign)))
        (new-status (if goal-reached status-successful status-failed))
      )
      (map-set campaigns
        { campaign-id: campaign-id }
        (merge campaign { status: new-status })
      )
      
      (ok new-status)
    )
  )
)

(define-public (withdraw-funds (campaign-id uint))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (creator (get creator campaign))
    )
    (asserts! (is-eq tx-sender creator) err-unauthorized)
    (asserts! (is-eq (get status campaign) status-successful) err-goal-not-met)
    (asserts! (not (get withdrawn campaign)) err-already-withdrawn)
    
    (let
      (
        (total-amount (get total-raised campaign))
        (platform-fee (/ (* total-amount platform-fee-percentage) u100))
        (creator-amount (- total-amount platform-fee))
      )
      (try! (as-contract (stx-transfer? creator-amount tx-sender creator)))
      
      (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
      
      (map-set campaigns
        { campaign-id: campaign-id }
        (merge campaign { withdrawn: true, status: status-withdrawn })
      )
      
      (ok creator-amount)
    )
  )
)

(define-public (claim-refund (campaign-id uint))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (contributor tx-sender)
      (contribution (unwrap! (map-get? contributions 
                               { campaign-id: campaign-id, contributor: contributor }) 
                             err-no-contribution))
    )
    (asserts! (>= stacks-block-height (get deadline campaign)) err-campaign-not-expired)
    (asserts! (is-eq (get status campaign) status-failed) err-invalid-status)
    (asserts! (not (get refunded contribution)) err-already-refunded)
    
    (let
      (
        (refund-amount (get amount contribution))
      )
      (try! (as-contract (stx-transfer? refund-amount tx-sender contributor)))
      
      (map-set contributions
        { campaign-id: campaign-id, contributor: contributor }
        (merge contribution { refunded: true })
      )
      
      (ok refund-amount)
    )
  )
)

(define-public (add-milestone (campaign-id uint) (milestone-id uint) (description (string-ascii 200)))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator campaign)) err-unauthorized)
    
    (map-set campaign-milestones
      { campaign-id: campaign-id, milestone-id: milestone-id }
      {
        description: description,
        completed: false,
        completed-at: u0
      }
    )
    
    (ok true)
  )
)

(define-public (mark-milestone-complete (campaign-id uint) (milestone-id uint))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (milestone (unwrap! (map-get? campaign-milestones 
                            { campaign-id: campaign-id, milestone-id: milestone-id }) 
                          err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator campaign)) err-unauthorized)
    
    (map-set campaign-milestones
      { campaign-id: campaign-id, milestone-id: milestone-id }
      (merge milestone {
        completed: true,
        completed-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

(define-public (post-campaign-update (campaign-id uint) (update-id uint) (message (string-ascii 300)))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator campaign)) err-unauthorized)
    
    (map-set campaign-updates
      { campaign-id: campaign-id, update-id: update-id }
      {
        message: message,
        posted-at: stacks-block-height
      }
    )
    
    (ok true)
  )
)

(define-public (extend-campaign-deadline (campaign-id uint) (additional-blocks uint))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator campaign)) err-unauthorized)
    (asserts! (is-eq (get status campaign) status-active) err-invalid-status)
    (asserts! (< stacks-block-height (get deadline campaign)) err-campaign-expired)
    (asserts! (> additional-blocks u0) err-invalid-amount)
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign {
        deadline: (+ (get deadline campaign) additional-blocks)
      })
    )
    
    (ok true)
  )
)

;; title: crowdfunding-portal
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

