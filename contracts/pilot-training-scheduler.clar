;; Aviation Pilot Recurrent Training Scheduler
;; A comprehensive system for managing pilot recurrent training, simulator sessions, and FAA compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-simulator-unavailable (err u105))
(define-constant err-invalid-date (err u106))
(define-constant err-already-completed (err u107))
(define-constant err-not-due (err u108))

;; Data Variables
(define-data-var next-pilot-id uint u1)
(define-data-var next-training-id uint u1)
(define-data-var next-simulator-id uint u1)
(define-data-var next-instructor-id uint u1)

;; Data Maps

;; Pilot registry with certification details
(define-map pilots
  { pilot-id: uint }
  {
    pilot-address: principal,
    license-number: (string-ascii 20),
    certification-expiry: uint,
    last-training-date: uint,
    total-training-hours: uint,
    compliance-status: bool,
    active: bool
  }
)

;; Training sessions
(define-map training-sessions
  { training-id: uint }
  {
    pilot-id: uint,
    simulator-id: uint,
    instructor-id: uint,
    scheduled-date: uint,
    duration-hours: uint,
    training-type: (string-ascii 30),
    status: (string-ascii 20),
    completion-date: uint,
    completion-score: uint,
    notes: (string-utf8 256)
  }
)

;; Simulator inventory
(define-map simulators
  { simulator-id: uint }
  {
    simulator-name: (string-ascii 50),
    aircraft-type: (string-ascii 30),
    available: bool,
    total-hours: uint,
    last-maintenance: uint
  }
)

;; Instructor records
(define-map instructors
  { instructor-id: uint }
  {
    instructor-address: principal,
    instructor-name: (string-ascii 50),
    certification-level: (string-ascii 20),
    active: bool,
    total-sessions: uint
  }
)

;; Pilot address to ID mapping
(define-map pilot-address-to-id
  { pilot-address: principal }
  { pilot-id: uint }
)

;; Simulator bookings by date
(define-map simulator-bookings
  { simulator-id: uint, date: uint }
  { training-id: uint, booked: bool }
)

;; Training history counter per pilot
(define-map pilot-training-count
  { pilot-id: uint }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-pilot (pilot-id uint))
  (map-get? pilots { pilot-id: pilot-id })
)

(define-read-only (get-pilot-by-address (pilot-address principal))
  (match (map-get? pilot-address-to-id { pilot-address: pilot-address })
    mapping (map-get? pilots { pilot-id: (get pilot-id mapping) })
    none
  )
)

(define-read-only (get-training-session (training-id uint))
  (map-get? training-sessions { training-id: training-id })
)

(define-read-only (get-simulator (simulator-id uint))
  (map-get? simulators { simulator-id: simulator-id })
)

(define-read-only (get-instructor (instructor-id uint))
  (map-get? instructors { instructor-id: instructor-id })
)

(define-read-only (check-pilot-compliance (pilot-id uint))
  (match (map-get? pilots { pilot-id: pilot-id })
    pilot (ok (get compliance-status pilot))
    err-not-found
  )
)

(define-read-only (get-pilot-training-count (pilot-id uint))
  (default-to { count: u0 } (map-get? pilot-training-count { pilot-id: pilot-id }))
)

(define-read-only (is-simulator-available (simulator-id uint) (date uint))
  (match (map-get? simulator-bookings { simulator-id: simulator-id, date: date })
    booking (not (get booked booking))
    true
  )
)

;; Public functions

;; Register a new pilot
(define-public (register-pilot (license-number (string-ascii 20)) (certification-expiry uint))
  (let
    (
      (pilot-id (var-get next-pilot-id))
    )
    (asserts! (is-none (map-get? pilot-address-to-id { pilot-address: tx-sender })) err-already-exists)
    (map-set pilots
      { pilot-id: pilot-id }
      {
        pilot-address: tx-sender,
        license-number: license-number,
        certification-expiry: certification-expiry,
        last-training-date: u0,
        total-training-hours: u0,
        compliance-status: true,
        active: true
      }
    )
    (map-set pilot-address-to-id
      { pilot-address: tx-sender }
      { pilot-id: pilot-id }
    )
    (var-set next-pilot-id (+ pilot-id u1))
    (ok pilot-id)
  )
)

;; Register a simulator
(define-public (register-simulator (simulator-name (string-ascii 50)) (aircraft-type (string-ascii 30)))
  (let
    (
      (simulator-id (var-get next-simulator-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set simulators
      { simulator-id: simulator-id }
      {
        simulator-name: simulator-name,
        aircraft-type: aircraft-type,
        available: true,
        total-hours: u0,
        last-maintenance: block-height
      }
    )
    (var-set next-simulator-id (+ simulator-id u1))
    (ok simulator-id)
  )
)

;; Register an instructor
(define-public (register-instructor (instructor-address principal) (instructor-name (string-ascii 50)) (certification-level (string-ascii 20)))
  (let
    (
      (instructor-id (var-get next-instructor-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set instructors
      { instructor-id: instructor-id }
      {
        instructor-address: instructor-address,
        instructor-name: instructor-name,
        certification-level: certification-level,
        active: true,
        total-sessions: u0
      }
    )
    (var-set next-instructor-id (+ instructor-id u1))
    (ok instructor-id)
  )
)

;; Schedule training session
(define-public (schedule-training (pilot-id uint) (simulator-id uint) (instructor-id uint) (scheduled-date uint) (duration-hours uint) (training-type (string-ascii 30)))
  (let
    (
      (training-id (var-get next-training-id))
    )
    (asserts! (is-some (map-get? pilots { pilot-id: pilot-id })) err-not-found)
    (asserts! (is-some (map-get? simulators { simulator-id: simulator-id })) err-not-found)
    (asserts! (is-some (map-get? instructors { instructor-id: instructor-id })) err-not-found)
    (asserts! (is-simulator-available simulator-id scheduled-date) err-simulator-unavailable)
    (asserts! (> scheduled-date block-height) err-invalid-date)
    
    (map-set training-sessions
      { training-id: training-id }
      {
        pilot-id: pilot-id,
        simulator-id: simulator-id,
        instructor-id: instructor-id,
        scheduled-date: scheduled-date,
        duration-hours: duration-hours,
        training-type: training-type,
        status: "scheduled",
        completion-date: u0,
        completion-score: u0,
        notes: u""
      }
    )
    
    (map-set simulator-bookings
      { simulator-id: simulator-id, date: scheduled-date }
      { training-id: training-id, booked: true }
    )
    
    (var-set next-training-id (+ training-id u1))
    (ok training-id)
  )
)

;; Record training completion
(define-public (record-completion (training-id uint) (completion-score uint) (notes (string-utf8 256)))
  (let
    (
      (training (unwrap! (map-get? training-sessions { training-id: training-id }) err-not-found))
      (pilot-id (get pilot-id training))
      (pilot (unwrap! (map-get? pilots { pilot-id: pilot-id }) err-not-found))
      (simulator (unwrap! (map-get? simulators { simulator-id: (get simulator-id training) }) err-not-found))
      (instructor (unwrap! (map-get? instructors { instructor-id: (get instructor-id training) }) err-not-found))
      (current-count (get count (get-pilot-training-count pilot-id)))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get instructor-address instructor))) err-unauthorized)
    (asserts! (is-eq (get status training) "scheduled") err-already-completed)
    
    ;; Update training session
    (map-set training-sessions
      { training-id: training-id }
      (merge training {
        status: "completed",
        completion-date: block-height,
        completion-score: completion-score,
        notes: notes
      })
    )
    
    ;; Update pilot record
    (map-set pilots
      { pilot-id: pilot-id }
      (merge pilot {
        last-training-date: block-height,
        total-training-hours: (+ (get total-training-hours pilot) (get duration-hours training)),
        compliance-status: true
      })
    )
    
    ;; Update simulator hours
    (map-set simulators
      { simulator-id: (get simulator-id training) }
      (merge simulator {
        total-hours: (+ (get total-hours simulator) (get duration-hours training))
      })
    )
    
    ;; Update instructor session count
    (map-set instructors
      { instructor-id: (get instructor-id training) }
      (merge instructor {
        total-sessions: (+ (get total-sessions instructor) u1)
      })
    )
    
    ;; Update pilot training count
    (map-set pilot-training-count
      { pilot-id: pilot-id }
      { count: (+ current-count u1) }
    )
    
    (ok true)
  )
)

;; Update pilot certification
(define-public (update-certification (pilot-id uint) (new-expiry uint))
  (let
    (
      (pilot (unwrap! (map-get? pilots { pilot-id: pilot-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get pilot-address pilot))) err-unauthorized)
    (asserts! (> new-expiry block-height) err-invalid-date)
    
    (map-set pilots
      { pilot-id: pilot-id }
      (merge pilot { certification-expiry: new-expiry })
    )
    (ok true)
  )
)

;; Cancel training session
(define-public (cancel-training (training-id uint))
  (let
    (
      (training (unwrap! (map-get? training-sessions { training-id: training-id }) err-not-found))
      (pilot (unwrap! (map-get? pilots { pilot-id: (get pilot-id training) }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get pilot-address pilot))) err-unauthorized)
    (asserts! (is-eq (get status training) "scheduled") err-invalid-status)
    
    ;; Update training status
    (map-set training-sessions
      { training-id: training-id }
      (merge training { status: "cancelled" })
    )
    
    ;; Free up simulator booking
    (map-delete simulator-bookings
      { simulator-id: (get simulator-id training), date: (get scheduled-date training) }
    )
    
    (ok true)
  )
)

;; Update simulator availability
(define-public (set-simulator-availability (simulator-id uint) (available bool))
  (let
    (
      (simulator (unwrap! (map-get? simulators { simulator-id: simulator-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set simulators
      { simulator-id: simulator-id }
      (merge simulator { available: available })
    )
    (ok true)
  )
)

;; Update pilot compliance status
(define-public (update-pilot-compliance (pilot-id uint) (compliance-status bool))
  (let
    (
      (pilot (unwrap! (map-get? pilots { pilot-id: pilot-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set pilots
      { pilot-id: pilot-id }
      (merge pilot { compliance-status: compliance-status })
    )
    (ok true)
  )
)

;; Deactivate pilot
(define-public (deactivate-pilot (pilot-id uint))
  (let
    (
      (pilot (unwrap! (map-get? pilots { pilot-id: pilot-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set pilots
      { pilot-id: pilot-id }
      (merge pilot { active: false })
    )
    (ok true)
  )
)


;; title: pilot-training-scheduler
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

