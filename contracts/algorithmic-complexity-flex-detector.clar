;; title: algorithmic-complexity-flex-detector
;; version: 1.0.0
;; summary: Tracks instances of algorithmic over-engineering for trivial datasets
;; description: This contract monitors and records cases where developers implement
;; sophisticated algorithms (O(n log n)) to replace simpler ones (O(n^2)) despite
;; processing only a handful of items where the performance difference is negligible.

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_COMPLEXITY (err u101))
(define-constant ERR_INVALID_DATASET_SIZE (err u102))
(define-constant ERR_RECORD_NOT_FOUND (err u103))
(define-constant ERR_ALREADY_REVIEWED (err u104))
(define-constant ERR_INVALID_RATING (err u105))

;; Complexity notation constants for reference
(define-constant COMPLEXITY_O_1 u1)
(define-constant COMPLEXITY_O_N u2)
(define-constant COMPLEXITY_O_N_LOG_N u3)
(define-constant COMPLEXITY_O_N_SQUARED u4)
(define-constant COMPLEXITY_O_N_CUBED u5)
(define-constant COMPLEXITY_O_2_N u6)

;; Thresholds for determining if optimization is premature
(define-constant TRIVIAL_DATASET_THRESHOLD u10)
(define-constant SMALL_DATASET_THRESHOLD u100)
(define-constant REASONABLE_OPTIMIZATION_THRESHOLD u1000)

;; Data Variables
(define-data-var total-records uint u0)
(define-data-var total-premature-optimizations uint u0)
(define-data-var contract-paused bool false)

;; Data Maps
;; Primary record of optimization instances
(define-map optimization-records
  { record-id: uint }
  {
    developer: principal,
    original-complexity: uint,
    new-complexity: uint,
    dataset-size: uint,
    timestamp: uint,
    is-premature: bool,
    severity-score: uint,
    reviewed: bool,
    reviewer-notes: (string-ascii 256)
  }
)

;; Track developer statistics
(define-map developer-stats
  { developer: principal }
  {
    total-optimizations: uint,
    premature-optimizations: uint,
    last-optimization-id: uint,
    reputation-score: uint
  }
)

;; Track complexity transition patterns
(define-map complexity-transitions
  { from-complexity: uint, to-complexity: uint }
  { count: uint, avg-dataset-size: uint }
)

;; Reviewer whitelist
(define-map authorized-reviewers
  { reviewer: principal }
  { authorized: bool, review-count: uint }
)

;; Private Functions

;; Calculate severity score based on complexity difference and dataset size
(define-private (calculate-severity-score (original-complexity uint) (new-complexity uint) (dataset-size uint))
  (let
    (
      (complexity-diff (if (> original-complexity new-complexity)
                          (- original-complexity new-complexity)
                          u0))
      (size-factor (if (<= dataset-size TRIVIAL_DATASET_THRESHOLD)
                      u10
                      (if (<= dataset-size SMALL_DATASET_THRESHOLD)
                          u5
                          u1)))
    )
    (* complexity-diff size-factor)
  )
)

;; Determine if optimization is premature
(define-private (is-optimization-premature (original-complexity uint) (new-complexity uint) (dataset-size uint))
  (and
    (> original-complexity new-complexity)
    (< dataset-size REASONABLE_OPTIMIZATION_THRESHOLD)
    (>= (- original-complexity new-complexity) u1)
  )
)

;; Update developer statistics
(define-private (update-developer-stats (developer principal) (record-id uint) (is-premature bool))
  (let
    (
      (current-stats (default-to
        { total-optimizations: u0, premature-optimizations: u0, last-optimization-id: u0, reputation-score: u100 }
        (map-get? developer-stats { developer: developer })
      ))
      (new-total (+ (get total-optimizations current-stats) u1))
      (new-premature (if is-premature
                        (+ (get premature-optimizations current-stats) u1)
                        (get premature-optimizations current-stats)))
      (reputation-adjustment (if is-premature u5 u0))
      (new-reputation (if (>= (get reputation-score current-stats) reputation-adjustment)
                         (- (get reputation-score current-stats) reputation-adjustment)
                         u0))
    )
    (map-set developer-stats
      { developer: developer }
      {
        total-optimizations: new-total,
        premature-optimizations: new-premature,
        last-optimization-id: record-id,
        reputation-score: new-reputation
      }
    )
  )
)

;; Update complexity transition tracking
(define-private (update-complexity-transitions (from-complexity uint) (to-complexity uint) (dataset-size uint))
  (let
    (
      (current-data (default-to
        { count: u0, avg-dataset-size: u0 }
        (map-get? complexity-transitions { from-complexity: from-complexity, to-complexity: to-complexity })
      ))
      (new-count (+ (get count current-data) u1))
      (total-size (+ (* (get avg-dataset-size current-data) (get count current-data)) dataset-size))
      (new-avg (/ total-size new-count))
    )
    (map-set complexity-transitions
      { from-complexity: from-complexity, to-complexity: to-complexity }
      { count: new-count, avg-dataset-size: new-avg }
    )
  )
)

;; Public Functions

;; Record a new optimization instance
(define-public (record-optimization-flex
    (original-complexity uint)
    (new-complexity uint)
    (dataset-size uint))
  (let
    (
      (record-id (+ (var-get total-records) u1))
      (is-premature (is-optimization-premature original-complexity new-complexity dataset-size))
      (severity (calculate-severity-score original-complexity new-complexity dataset-size))
    )
    ;; Validation
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (and (>= original-complexity COMPLEXITY_O_1) (<= original-complexity COMPLEXITY_O_2_N)) ERR_INVALID_COMPLEXITY)
    (asserts! (and (>= new-complexity COMPLEXITY_O_1) (<= new-complexity COMPLEXITY_O_2_N)) ERR_INVALID_COMPLEXITY)
    (asserts! (> dataset-size u0) ERR_INVALID_DATASET_SIZE)
    
    ;; Store the record
    (map-set optimization-records
      { record-id: record-id }
      {
        developer: tx-sender,
        original-complexity: original-complexity,
        new-complexity: new-complexity,
        dataset-size: dataset-size,
        timestamp: stacks-block-height,
        is-premature: is-premature,
        severity-score: severity,
        reviewed: false,
        reviewer-notes: ""
      }
    )
    
    ;; Update statistics
    (var-set total-records record-id)
    (if is-premature
      (var-set total-premature-optimizations (+ (var-get total-premature-optimizations) u1))
      true
    )
    
    ;; Update developer stats and transitions
    (update-developer-stats tx-sender record-id is-premature)
    (update-complexity-transitions original-complexity new-complexity dataset-size)
    
    (ok record-id)
  )
)

;; Add reviewer authorization (only contract owner)
(define-public (authorize-reviewer (reviewer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set authorized-reviewers
      { reviewer: reviewer }
      { authorized: true, review-count: u0 }
    )
    (ok true)
  )
)

;; Review and add notes to an optimization record
(define-public (review-optimization (record-id uint) (notes (string-ascii 256)) (rating uint))
  (let
    (
      (record (unwrap! (map-get? optimization-records { record-id: record-id }) ERR_RECORD_NOT_FOUND))
      (reviewer-data (unwrap! (map-get? authorized-reviewers { reviewer: tx-sender }) ERR_UNAUTHORIZED))
    )
    (asserts! (get authorized reviewer-data) ERR_UNAUTHORIZED)
    (asserts! (not (get reviewed record)) ERR_ALREADY_REVIEWED)
    (asserts! (<= rating u10) ERR_INVALID_RATING)
    
    ;; Update record with review
    (map-set optimization-records
      { record-id: record-id }
      (merge record { reviewed: true, reviewer-notes: notes })
    )
    
    ;; Update reviewer stats
    (map-set authorized-reviewers
      { reviewer: tx-sender }
      (merge reviewer-data { review-count: (+ (get review-count reviewer-data) u1) })
    )
    
    (ok true)
  )
)

;; Pause contract (only owner)
(define-public (toggle-contract-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))
  )
)

;; Read-Only Functions

;; Get optimization record by ID
(define-read-only (get-optimization-record (record-id uint))
  (map-get? optimization-records { record-id: record-id })
)

;; Get developer statistics
(define-read-only (get-developer-stats (developer principal))
  (map-get? developer-stats { developer: developer })
)

;; Get complexity transition data
(define-read-only (get-complexity-transition (from-complexity uint) (to-complexity uint))
  (map-get? complexity-transitions { from-complexity: from-complexity, to-complexity: to-complexity })
)

;; Get total records count
(define-read-only (get-total-records)
  (ok (var-get total-records))
)

;; Get total premature optimizations
(define-read-only (get-total-premature-optimizations)
  (ok (var-get total-premature-optimizations))
)

;; Calculate premature optimization rate
(define-read-only (get-premature-optimization-rate)
  (let
    (
      (total (var-get total-records))
      (premature (var-get total-premature-optimizations))
    )
    (if (> total u0)
      (ok (/ (* premature u100) total))
      (ok u0)
    )
  )
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

;; Check if address is authorized reviewer
(define-read-only (is-authorized-reviewer (reviewer principal))
  (match (map-get? authorized-reviewers { reviewer: reviewer })
    reviewer-data (ok (get authorized reviewer-data))
    (ok false)
  )
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok CONTRACT_OWNER)
)

