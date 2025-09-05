;; title: community-policing-trust
;; Community Policing Trust Management Contract
;; Facilitates transparent community feedback and officer accountability systems

;; constants
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-OFFICER-NOT-FOUND (err u201))
(define-constant ERR-FEEDBACK-NOT-FOUND (err u202))
(define-constant ERR-INVALID-RATING (err u203))
(define-constant ERR-DUPLICATE-FEEDBACK (err u204))

;; Rating constants
(define-constant MIN-RATING u1)
(define-constant MAX-RATING u5)

;; data vars
(define-data-var next-officer-id uint u1)
(define-data-var next-feedback-id uint u1)

;; data maps
(define-map officers
  { officer-id: uint }
  {
    badge-number: (string-ascii 20),
    department: (string-ascii 50),
    rank: (string-ascii 30),
    years-of-service: uint,
    total-interactions: uint,
    average-rating: uint,
    total-rating-points: uint,
    active-status: bool
  }
)

(define-map community-feedback
  { feedback-id: uint }
  {
    officer-id: uint,
    submitter: principal,
    interaction-date: uint,
    rating: uint,
    category: (string-ascii 50),
    description: (string-ascii 500),
    is-anonymous: bool,
    submission-timestamp: uint
  }
)

(define-map officer-ratings
  { officer-id: uint, submitter: principal }
  {
    rating: uint,
    last-updated: uint
  }
)

;; public functions
(define-public (register-officer (badge-number (string-ascii 20)) (department (string-ascii 50)) (rank (string-ascii 30)) (years-of-service uint))
  (let 
    (
      (officer-id (var-get next-officer-id))
    )
    (map-set officers
      { officer-id: officer-id }
      {
        badge-number: badge-number,
        department: department,
        rank: rank,
        years-of-service: years-of-service,
        total-interactions: u0,
        average-rating: u0,
        total-rating-points: u0,
        active-status: true
      }
    )
    (var-set next-officer-id (+ officer-id u1))
    (ok officer-id)
  )
)

(define-public (submit-feedback (officer-id uint) (rating uint) (category (string-ascii 50)) (description (string-ascii 500)) (is-anonymous bool))
  (let 
    (
      (feedback-id (var-get next-feedback-id))
      (officer (unwrap! (map-get? officers { officer-id: officer-id }) ERR-OFFICER-NOT-FOUND))
      (current-time (stacks-block-height))
    )
    (asserts! (and (>= rating MIN-RATING) (<= rating MAX-RATING)) ERR-INVALID-RATING)
    
    ;; Check if user has already rated this officer
    (asserts! (is-none (map-get? officer-ratings { officer-id: officer-id, submitter: tx-sender })) ERR-DUPLICATE-FEEDBACK)
    
    ;; Record the feedback
    (map-set community-feedback
      { feedback-id: feedback-id }
      {
        officer-id: officer-id,
        submitter: tx-sender,
        interaction-date: current-time,
        rating: rating,
        category: category,
        description: description,
        is-anonymous: is-anonymous,
        submission-timestamp: current-time
      }
    )
    
    ;; Update officer rating record
    (map-set officer-ratings
      { officer-id: officer-id, submitter: tx-sender }
      {
        rating: rating,
        last-updated: current-time
      }
    )
    
    ;; Update officer statistics
    (let 
      (
        (new-total-interactions (+ (get total-interactions officer) u1))
        (new-total-rating-points (+ (get total-rating-points officer) rating))
        (new-average-rating (/ new-total-rating-points new-total-interactions))
      )
      (map-set officers
        { officer-id: officer-id }
        (merge officer {
          total-interactions: new-total-interactions,
          total-rating-points: new-total-rating-points,
          average-rating: new-average-rating
        })
      )
    )
    
    (var-set next-feedback-id (+ feedback-id u1))
    (ok feedback-id)
  )
)

(define-public (update-officer-status (officer-id uint) (active-status bool))
  (let 
    (
      (officer (unwrap! (map-get? officers { officer-id: officer-id }) ERR-OFFICER-NOT-FOUND))
    )
    ;; Only allow department officials to update officer status (simplified - in real implementation would check roles)
    (map-set officers
      { officer-id: officer-id }
      (merge officer { active-status: active-status })
    )
    (ok true)
  )
)

(define-public (update-rating (officer-id uint) (new-rating uint))
  (let 
    (
      (officer (unwrap! (map-get? officers { officer-id: officer-id }) ERR-OFFICER-NOT-FOUND))
      (existing-rating (map-get? officer-ratings { officer-id: officer-id, submitter: tx-sender }))
      (current-time (stacks-block-height))
    )
    (asserts! (and (>= new-rating MIN-RATING) (<= new-rating MAX-RATING)) ERR-INVALID-RATING)
    (asserts! (is-some existing-rating) ERR-FEEDBACK-NOT-FOUND)
    
    (let 
      (
        (old-rating (get rating (unwrap-panic existing-rating)))
        (rating-difference (if (> new-rating old-rating) 
                            (- new-rating old-rating) 
                            (- old-rating new-rating)))
        (new-total-points (if (> new-rating old-rating)
                           (+ (get total-rating-points officer) rating-difference)
                           (- (get total-rating-points officer) rating-difference)))
        (new-average (if (> (get total-interactions officer) u0)
                      (/ new-total-points (get total-interactions officer))
                      u0))
      )
      ;; Update the rating record
      (map-set officer-ratings
        { officer-id: officer-id, submitter: tx-sender }
        {
          rating: new-rating,
          last-updated: current-time
        }
      )
      
      ;; Update officer statistics
      (map-set officers
        { officer-id: officer-id }
        (merge officer {
          total-rating-points: new-total-points,
          average-rating: new-average
        })
      )
    )
    
    (ok true)
  )
)

;; read only functions
(define-read-only (get-officer (officer-id uint))
  (map-get? officers { officer-id: officer-id })
)

(define-read-only (get-feedback (feedback-id uint))
  (map-get? community-feedback { feedback-id: feedback-id })
)

(define-read-only (get-officer-rating (officer-id uint) (user principal))
  (map-get? officer-ratings { officer-id: officer-id, submitter: user })
)

(define-read-only (get-officer-average-rating (officer-id uint))
  (match (map-get? officers { officer-id: officer-id })
    officer (some (get average-rating officer))
    none
  )
)

(define-read-only (get-officer-interaction-count (officer-id uint))
  (match (map-get? officers { officer-id: officer-id })
    officer (some (get total-interactions officer))
    none
  )
)

;; private functions
(define-private (calculate-weighted-score (rating uint) (interaction-count uint))
  ;; Simple weighted scoring - could be enhanced with more sophisticated algorithms
  (if (> interaction-count u10)
    rating
    (/ (+ (* rating u7) (* u3 u3)) u10) ;; Adjust new officers' scores slightly toward neutral
  )
)
