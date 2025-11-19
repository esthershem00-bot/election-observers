;; Election Observers Smart Contract
;; Enables NGOs to verify and report elections through on-chain evidence

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-OBSERVER-NOT-FOUND (err u101))
(define-constant ERR-OBSERVER-NOT-APPROVED (err u102))
(define-constant ERR-ALREADY-REGISTERED (err u103))
(define-constant ERR-ELECTION-NOT-FOUND (err u104))
(define-constant ERR-REPORT-NOT-FOUND (err u105))
(define-constant ERR-ALREADY-VALIDATED (err u106))
(define-constant ERR-CANNOT-VALIDATE-OWN (err u107))
(define-constant ERR-ELECTION-CLOSED (err u108))
(define-constant ERR-INVALID-PARAMETERS (err u109))
(define-constant ERR-ALREADY-EXISTS (err u110))

;; Validation threshold for report verification
(define-constant VALIDATION-THRESHOLD u3)

;; Election status codes
(define-constant STATUS-PENDING u0)
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-CLOSED u2)
(define-constant STATUS-CERTIFIED u3)

;; Report status codes
(define-constant REPORT-PENDING u0)
(define-constant REPORT-VERIFIED u1)
(define-constant REPORT-DISPUTED u2)

;; Report categories
(define-constant CATEGORY-VOTING-PROCESS u1)
(define-constant CATEGORY-VOTE-COUNTING u2)
(define-constant CATEGORY-IRREGULARITY u3)
(define-constant CATEGORY-VIOLATION u4)
(define-constant CATEGORY-GENERAL u5)

;; Data Variables
(define-data-var next-observer-id uint u1)
(define-data-var next-election-id uint u1)
(define-data-var next-report-id uint u1)
(define-data-var total-observers uint u0)
(define-data-var total-elections uint u0)
(define-data-var total-reports uint u0)

;; Data Maps

;; Observer registry
(define-map observers
  principal
  {
    observer-id: uint,
    organization-name: (string-ascii 100),
    approved: bool,
    registered-at: uint,
    reports-submitted: uint,
    reputation-score: uint,
    active: bool
  }
)

;; Election registry
(define-map elections
  uint
  {
    election-name: (string-ascii 100),
    location: (string-ascii 100),
    start-date: uint,
    end-date: uint,
    election-type: (string-ascii 50),
    status: uint,
    created-by: principal,
    created-at: uint,
    total-reports: uint,
    verified-reports: uint
  }
)

;; Observation reports
(define-map reports
  uint
  {
    observer: principal,
    election-id: uint,
    location-detail: (string-ascii 100),
    evidence-hash: (string-ascii 64),
    category: uint,
    severity: uint,
    description: (string-ascii 500),
    submitted-at: uint,
    validation-count: uint,
    dispute-count: uint,
    status: uint
  }
)

;; Validation records
(define-map validations
  { report-id: uint, validator: principal }
  {
    approved: bool,
    comment-hash: (string-ascii 64),
    validated-at: uint
  }
)

;; Observer ID lookup
(define-map observer-ids
  uint
  principal
)

;; Election reports tracking
(define-map election-reports
  { election-id: uint, report-id: uint }
  bool
)

;; Observer reports tracking
(define-map observer-report-list
  { observer: principal, report-id: uint }
  bool
)

;; Read-only functions

(define-read-only (get-observer (observer-principal principal))
  (map-get? observers observer-principal)
)

(define-read-only (get-election (election-id uint))
  (map-get? elections election-id)
)

(define-read-only (get-report (report-id uint))
  (map-get? reports report-id)
)

(define-read-only (get-validation (report-id uint) (validator principal))
  (map-get? validations { report-id: report-id, validator: validator })
)

(define-read-only (is-observer-approved (observer-principal principal))
  (match (map-get? observers observer-principal)
    observer-data (get approved observer-data)
    false
  )
)

(define-read-only (get-total-observers)
  (var-get total-observers)
)

(define-read-only (get-total-elections)
  (var-get total-elections)
)

(define-read-only (get-total-reports)
  (var-get total-reports)
)

(define-read-only (has-validated-report (report-id uint) (validator principal))
  (is-some (map-get? validations { report-id: report-id, validator: validator }))
)

(define-read-only (get-observer-by-id (observer-id uint))
  (match (map-get? observer-ids observer-id)
    observer-principal (map-get? observers observer-principal)
    none
  )
)

(define-read-only (is-election-active (election-id uint))
  (match (map-get? elections election-id)
    election-data (is-eq (get status election-data) STATUS-ACTIVE)
    false
  )
)

(define-read-only (get-report-validation-status (report-id uint))
  (match (map-get? reports report-id)
    report-data {
      validation-count: (get validation-count report-data),
      dispute-count: (get dispute-count report-data),
      status: (get status report-data),
      verified: (>= (get validation-count report-data) VALIDATION-THRESHOLD)
    }
    { validation-count: u0, dispute-count: u0, status: u0, verified: false }
  )
)

;; Public functions

;; Register as an observer
(define-public (register-observer (organization-name (string-ascii 100)))
  (let
    (
      (observer-principal tx-sender)
      (current-id (var-get next-observer-id))
    )
    (asserts! (is-none (map-get? observers observer-principal)) ERR-ALREADY-REGISTERED)
    (asserts! (> (len organization-name) u0) ERR-INVALID-PARAMETERS)
    
    (map-set observers
      observer-principal
      {
        observer-id: current-id,
        organization-name: organization-name,
        approved: false,
        registered-at: stacks-block-height,
        reports-submitted: u0,
        reputation-score: u0,
        active: true
      }
    )
    
    (map-set observer-ids current-id observer-principal)
    (var-set next-observer-id (+ current-id u1))
    (var-set total-observers (+ (var-get total-observers) u1))
    
    (ok current-id)
  )
)

;; Approve an observer (only contract owner)
(define-public (approve-observer (observer-principal principal))
  (let
    (
      (observer-data (unwrap! (map-get? observers observer-principal) ERR-OBSERVER-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set observers
      observer-principal
      (merge observer-data { approved: true })
    )
    
    (ok true)
  )
)

;; Revoke observer approval (only contract owner)
(define-public (revoke-observer (observer-principal principal))
  (let
    (
      (observer-data (unwrap! (map-get? observers observer-principal) ERR-OBSERVER-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set observers
      observer-principal
      (merge observer-data { approved: false, active: false })
    )
    
    (ok true)
  )
)

;; Register a new election (only contract owner or approved observers)
(define-public (register-election 
  (election-name (string-ascii 100))
  (location (string-ascii 100))
  (start-date uint)
  (end-date uint)
  (election-type (string-ascii 50))
)
  (let
    (
      (election-id (var-get next-election-id))
    )
    (asserts! 
      (or 
        (is-eq tx-sender CONTRACT-OWNER)
        (is-observer-approved tx-sender)
      )
      ERR-NOT-AUTHORIZED
    )
    (asserts! (> (len election-name) u0) ERR-INVALID-PARAMETERS)
    (asserts! (> end-date start-date) ERR-INVALID-PARAMETERS)
    
    (map-set elections
      election-id
      {
        election-name: election-name,
        location: location,
        start-date: start-date,
        end-date: end-date,
        election-type: election-type,
        status: STATUS-PENDING,
        created-by: tx-sender,
        created-at: stacks-block-height,
        total-reports: u0,
        verified-reports: u0
      }
    )
    
    (var-set next-election-id (+ election-id u1))
    (var-set total-elections (+ (var-get total-elections) u1))
    
    (ok election-id)
  )
)

;; Activate an election (only contract owner)
(define-public (activate-election (election-id uint))
  (let
    (
      (election-data (unwrap! (map-get? elections election-id) ERR-ELECTION-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status election-data) STATUS-PENDING) ERR-INVALID-PARAMETERS)
    
    (map-set elections
      election-id
      (merge election-data { status: STATUS-ACTIVE })
    )
    
    (ok true)
  )
)

;; Close an election (only contract owner)
(define-public (close-election (election-id uint))
  (let
    (
      (election-data (unwrap! (map-get? elections election-id) ERR-ELECTION-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status election-data) STATUS-ACTIVE) ERR-INVALID-PARAMETERS)
    
    (map-set elections
      election-id
      (merge election-data { status: STATUS-CLOSED })
    )
    
    (ok true)
  )
)

;; Submit an observation report
(define-public (submit-report
  (election-id uint)
  (location-detail (string-ascii 100))
  (evidence-hash (string-ascii 64))
  (category uint)
  (severity uint)
  (description (string-ascii 500))
)
  (let
    (
      (report-id (var-get next-report-id))
      (observer-data (unwrap! (map-get? observers tx-sender) ERR-OBSERVER-NOT-FOUND))
      (election-data (unwrap! (map-get? elections election-id) ERR-ELECTION-NOT-FOUND))
    )
    (asserts! (get approved observer-data) ERR-OBSERVER-NOT-APPROVED)
    (asserts! (is-eq (get status election-data) STATUS-ACTIVE) ERR-ELECTION-CLOSED)
    (asserts! (> (len evidence-hash) u0) ERR-INVALID-PARAMETERS)
    (asserts! (and (>= category u1) (<= category u5)) ERR-INVALID-PARAMETERS)
    (asserts! (and (>= severity u1) (<= severity u10)) ERR-INVALID-PARAMETERS)
    
    (map-set reports
      report-id
      {
        observer: tx-sender,
        election-id: election-id,
        location-detail: location-detail,
        evidence-hash: evidence-hash,
        category: category,
        severity: severity,
        description: description,
        submitted-at: stacks-block-height,
        validation-count: u0,
        dispute-count: u0,
        status: REPORT-PENDING
      }
    )
    
    (map-set election-reports
      { election-id: election-id, report-id: report-id }
      true
    )
    
    (map-set observer-report-list
      { observer: tx-sender, report-id: report-id }
      true
    )
    
    (map-set observers
      tx-sender
      (merge observer-data 
        { 
          reports-submitted: (+ (get reports-submitted observer-data) u1),
          reputation-score: (+ (get reputation-score observer-data) u1)
        }
      )
    )
    
    (map-set elections
      election-id
      (merge election-data { total-reports: (+ (get total-reports election-data) u1) })
    )
    
    (var-set next-report-id (+ report-id u1))
    (var-set total-reports (+ (var-get total-reports) u1))
    
    (ok report-id)
  )
)

;; Validate a report (approve)
(define-public (validate-report (report-id uint) (comment-hash (string-ascii 64)))
  (let
    (
      (report-data (unwrap! (map-get? reports report-id) ERR-REPORT-NOT-FOUND))
      (observer-data (unwrap! (map-get? observers tx-sender) ERR-OBSERVER-NOT-FOUND))
      (report-observer (get observer report-data))
      (current-validations (get validation-count report-data))
      (new-validations (+ current-validations u1))
    )
    (asserts! (get approved observer-data) ERR-OBSERVER-NOT-APPROVED)
    (asserts! (not (is-eq tx-sender report-observer)) ERR-CANNOT-VALIDATE-OWN)
    (asserts! (not (has-validated-report report-id tx-sender)) ERR-ALREADY-VALIDATED)
    
    (map-set validations
      { report-id: report-id, validator: tx-sender }
      {
        approved: true,
        comment-hash: comment-hash,
        validated-at: stacks-block-height
      }
    )
    
    (let
      (
        (new-status 
          (if (>= new-validations VALIDATION-THRESHOLD)
            REPORT-VERIFIED
            REPORT-PENDING
          )
        )
      )
      (map-set reports
        report-id
        (merge report-data 
          { 
            validation-count: new-validations,
            status: new-status
          }
        )
      )
      
      (if (is-eq new-status REPORT-VERIFIED)
        (let
          (
            (election-data (unwrap! (map-get? elections (get election-id report-data)) ERR-ELECTION-NOT-FOUND))
          )
          (map-set elections
            (get election-id report-data)
            (merge election-data { verified-reports: (+ (get verified-reports election-data) u1) })
          )
          (ok true)
        )
        (ok true)
      )
    )
  )
)

;; Dispute a report
(define-public (dispute-report (report-id uint) (comment-hash (string-ascii 64)))
  (let
    (
      (report-data (unwrap! (map-get? reports report-id) ERR-REPORT-NOT-FOUND))
      (observer-data (unwrap! (map-get? observers tx-sender) ERR-OBSERVER-NOT-FOUND))
      (report-observer (get observer report-data))
      (current-disputes (get dispute-count report-data))
    )
    (asserts! (get approved observer-data) ERR-OBSERVER-NOT-APPROVED)
    (asserts! (not (is-eq tx-sender report-observer)) ERR-CANNOT-VALIDATE-OWN)
    (asserts! (not (has-validated-report report-id tx-sender)) ERR-ALREADY-VALIDATED)
    
    (map-set validations
      { report-id: report-id, validator: tx-sender }
      {
        approved: false,
        comment-hash: comment-hash,
        validated-at: stacks-block-height
      }
    )
    
    (map-set reports
      report-id
      (merge report-data 
        { 
          dispute-count: (+ current-disputes u1),
          status: REPORT-DISPUTED
        }
      )
    )
    
    (ok true)
  )
)

;; Update observer reputation (only contract owner)
(define-public (update-reputation (observer-principal principal) (new-score uint))
  (let
    (
      (observer-data (unwrap! (map-get? observers observer-principal) ERR-OBSERVER-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set observers
      observer-principal
      (merge observer-data { reputation-score: new-score })
    )
    
    (ok true)
  )
)

;; Certify election results (only contract owner)
(define-public (certify-election (election-id uint))
  (let
    (
      (election-data (unwrap! (map-get? elections election-id) ERR-ELECTION-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status election-data) STATUS-CLOSED) ERR-INVALID-PARAMETERS)
    
    (map-set elections
      election-id
      (merge election-data { status: STATUS-CERTIFIED })
    )
    
    (ok true)
  )
)

;; title: election-observers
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

