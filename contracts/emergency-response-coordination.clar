;; title: emergency-response-coordination
;; Emergency Response and Resource Coordination Contract
;; Manages incident logging, resource allocation, and response tracking

;; constants
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-INCIDENT-NOT-FOUND (err u101))
(define-constant ERR-INCIDENT-CLOSED (err u102))
(define-constant ERR-INVALID-STATUS (err u103))
(define-constant ERR-INSUFFICIENT-RESOURCES (err u104))

;; Status constants
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-IN-PROGRESS u2)
(define-constant STATUS-RESOLVED u3)
(define-constant STATUS-CLOSED u4)

;; data vars
(define-data-var next-incident-id uint u1)
(define-data-var next-resource-id uint u1)

;; data maps
(define-map incidents 
  { incident-id: uint }
  {
    reporter: principal,
    location: (string-ascii 100),
    incident-type: (string-ascii 50),
    description: (string-ascii 500),
    priority-level: uint,
    status: uint,
    created-at: uint,
    updated-at: uint,
    assigned-resources: (list 10 uint)
  }
)

(define-map resources
  { resource-id: uint }
  {
    resource-type: (string-ascii 50),
    location: (string-ascii 100),
    status: (string-ascii 20),
    capacity: uint,
    allocated-to: (optional uint)
  }
)

;; public functions
(define-public (log-incident (location (string-ascii 100)) (incident-type (string-ascii 50)) (description (string-ascii 500)) (priority-level uint))
  (let 
    (
      (incident-id (var-get next-incident-id))
      (current-time (stacks-block-height))
    )
    (map-set incidents
      { incident-id: incident-id }
      {
        reporter: tx-sender,
        location: location,
        incident-type: incident-type,
        description: description,
        priority-level: priority-level,
        status: STATUS-ACTIVE,
        created-at: current-time,
        updated-at: current-time,
        assigned-resources: (list)
      }
    )
    (var-set next-incident-id (+ incident-id u1))
    (ok incident-id)
  )
)

(define-public (register-resource (resource-type (string-ascii 50)) (location (string-ascii 100)) (capacity uint))
  (let 
    (
      (resource-id (var-get next-resource-id))
    )
    (map-set resources
      { resource-id: resource-id }
      {
        resource-type: resource-type,
        location: location,
        status: "available",
        capacity: capacity,
        allocated-to: none
      }
    )
    (var-set next-resource-id (+ resource-id u1))
    (ok resource-id)
  )
)

(define-public (allocate-resource (incident-id uint) (resource-id uint))
  (let 
    (
      (incident (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
      (resource (unwrap! (map-get? resources { resource-id: resource-id }) ERR-INSUFFICIENT-RESOURCES))
    )
    (asserts! (or (is-eq (get status incident) STATUS-ACTIVE) (is-eq (get status incident) STATUS-IN-PROGRESS)) ERR-INCIDENT-CLOSED)
    (asserts! (is-eq (get status resource) "available") ERR-INSUFFICIENT-RESOURCES)
    
    ;; Update resource allocation
    (map-set resources
      { resource-id: resource-id }
      (merge resource { status: "allocated", allocated-to: (some incident-id) })
    )
    
    ;; Update incident with assigned resource
    (map-set incidents
      { incident-id: incident-id }
      (merge incident { 
        assigned-resources: (unwrap! (as-max-len? (append (get assigned-resources incident) resource-id) u10) ERR-INSUFFICIENT-RESOURCES),
        status: STATUS-IN-PROGRESS,
        updated-at: (stacks-block-height)
      })
    )
    
    (ok true)
  )
)

(define-public (update-incident-status (incident-id uint) (new-status uint))
  (let 
    (
      (incident (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender (get reporter incident))) ERR-UNAUTHORIZED)
    (asserts! (and (>= new-status STATUS-ACTIVE) (<= new-status STATUS-CLOSED)) ERR-INVALID-STATUS)
    
    (map-set incidents
      { incident-id: incident-id }
      (merge incident { status: new-status, updated-at: (stacks-block-height) })
    )
    
    ;; If incident is closed, release allocated resources
    (if (is-eq new-status STATUS-CLOSED)
      (begin
        (map release-resource (get assigned-resources incident))
        (ok true)
      )
      (ok true)
    )
  )
)

;; read only functions
(define-read-only (get-incident (incident-id uint))
  (map-get? incidents { incident-id: incident-id })
)

(define-read-only (get-resource (resource-id uint))
  (map-get? resources { resource-id: resource-id })
)

(define-read-only (get-active-incidents)
  (ok "Use off-chain indexing to query active incidents")
)

(define-read-only (get-available-resources)
  (ok "Use off-chain indexing to query available resources")
)

;; private functions
(define-private (release-resource (resource-id uint))
  (match (map-get? resources { resource-id: resource-id })
    resource
    (begin
      (map-set resources
        { resource-id: resource-id }
        (merge resource { status: "available", allocated-to: none })
      )
      true
    )
    false
  )
)
