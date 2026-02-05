;; title: course-completion-to-retention-ratio
;; version: 1.0.0
;; summary: Tracks tutorial completion and knowledge retention after 48 hours
;; description: Measures the percentage of tutorial knowledge retained 48 hours after course completion

;; =====================================================
;; CONSTANTS
;; =====================================================

(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-score (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-input (err u105))

(define-constant retention-period u48) ;; 48 hours in hours
(define-constant max-score u100)
(define-constant min-score u0)

;; =====================================================
;; DATA VARIABLES
;; =====================================================

(define-data-var total-courses-tracked uint u0)
(define-data-var total-users uint u0)
(define-data-var platform-average-retention uint u0)

;; =====================================================
;; DATA MAPS
;; =====================================================

;; Store course information for each user
(define-map courses
  { user: principal, course-id: (string-ascii 100) }
  {
    course-name: (string-utf8 200),
    initial-score: uint,
    retention-score: uint,
    completion-timestamp: uint,
    retention-test-timestamp: uint,
    is-retention-tested: bool,
    retention-ratio: uint
  }
)

;; Track user statistics
(define-map user-stats
  { user: principal }
  {
    total-courses: uint,
    average-retention: uint,
    courses-tested: uint,
    total-retention-points: uint
  }
)

;; Store global course statistics
(define-map course-global-stats
  { course-id: (string-ascii 100) }
  {
    total-completions: uint,
    average-retention: uint,
    total-retention-sum: uint
  }
)

;; =====================================================
;; PRIVATE FUNCTIONS
;; =====================================================

;; Calculate retention ratio as percentage
(define-private (calculate-retention-ratio (initial uint) (retention uint))
  (if (is-eq initial u0)
    u0
    (/ (* retention u100) initial)
  )
)

;; Update platform average retention
(define-private (update-platform-average)
  (let
    (
      (total-courses (var-get total-courses-tracked))
    )
    (ok true)
  )
)

;; Validate score range
(define-private (is-valid-score (score uint))
  (and (>= score min-score) (<= score max-score))
)

;; =====================================================
;; PUBLIC FUNCTIONS
;; =====================================================

;; Register a completed course with initial assessment score
(define-public (register-course 
  (course-id (string-ascii 100))
  (course-name (string-utf8 200))
  (initial-score uint)
  (completion-timestamp uint)
)
  (let
    (
      (user tx-sender)
      (course-key { user: user, course-id: course-id })
    )
    ;; Validate inputs
    (asserts! (is-valid-score initial-score) err-invalid-score)
    (asserts! (> (len course-id) u0) err-invalid-input)
    (asserts! (> (len course-name) u0) err-invalid-input)
    
    ;; Check if course already exists for this user
    (asserts! (is-none (map-get? courses course-key)) err-already-exists)
    
    ;; Store course data
    (map-set courses
      course-key
      {
        course-name: course-name,
        initial-score: initial-score,
        retention-score: u0,
        completion-timestamp: completion-timestamp,
        retention-test-timestamp: u0,
        is-retention-tested: false,
        retention-ratio: u0
      }
    )
    
    ;; Update or initialize user stats
    (match (map-get? user-stats { user: user })
      existing-stats
        (map-set user-stats
          { user: user }
          (merge existing-stats { total-courses: (+ (get total-courses existing-stats) u1) })
        )
      ;; First course for this user
      (begin
        (map-set user-stats
          { user: user }
          {
            total-courses: u1,
            average-retention: u0,
            courses-tested: u0,
            total-retention-points: u0
          }
        )
        (var-set total-users (+ (var-get total-users) u1))
      )
    )
    
    ;; Update global course stats
    (match (map-get? course-global-stats { course-id: course-id })
      existing-global
        (map-set course-global-stats
          { course-id: course-id }
          (merge existing-global { total-completions: (+ (get total-completions existing-global) u1) })
        )
      (map-set course-global-stats
        { course-id: course-id }
        {
          total-completions: u1,
          average-retention: u0,
          total-retention-sum: u0
        }
      )
    )
    
    ;; Increment total courses tracked
    (var-set total-courses-tracked (+ (var-get total-courses-tracked) u1))
    
    (ok true)
  )
)

;; Record retention test results 48 hours after course completion
(define-public (record-retention-test
  (course-id (string-ascii 100))
  (retention-score uint)
  (test-timestamp uint)
)
  (let
    (
      (user tx-sender)
      (course-key { user: user, course-id: course-id })
      (course-data (unwrap! (map-get? courses course-key) err-not-found))
      (initial-score (get initial-score course-data))
      (retention-ratio (calculate-retention-ratio initial-score retention-score))
    )
    ;; Validate score
    (asserts! (is-valid-score retention-score) err-invalid-score)
    
    ;; Check if already tested
    (asserts! (not (get is-retention-tested course-data)) err-already-exists)
    
    ;; Update course with retention test results
    (map-set courses
      course-key
      (merge course-data
        {
          retention-score: retention-score,
          retention-test-timestamp: test-timestamp,
          is-retention-tested: true,
          retention-ratio: retention-ratio
        }
      )
    )
    
    ;; Update user statistics
    (unwrap! 
      (match (map-get? user-stats { user: user })
        user-data
          (let
            (
              (new-courses-tested (+ (get courses-tested user-data) u1))
              (new-total-retention (+ (get total-retention-points user-data) retention-ratio))
              (new-average (/ new-total-retention new-courses-tested))
            )
            (ok (map-set user-stats
              { user: user }
              (merge user-data
                {
                  courses-tested: new-courses-tested,
                  total-retention-points: new-total-retention,
                  average-retention: new-average
                }
              )
            ))
          )
        err-not-found
      )
      err-not-found
    )
    
    ;; Update global course statistics
    (unwrap!
      (match (map-get? course-global-stats { course-id: course-id })
        global-data
          (let
            (
              (new-retention-sum (+ (get total-retention-sum global-data) retention-ratio))
              (total-comps (get total-completions global-data))
              (new-avg (/ new-retention-sum total-comps))
            )
            (ok (map-set course-global-stats
              { course-id: course-id }
              (merge global-data
                {
                  total-retention-sum: new-retention-sum,
                  average-retention: new-avg
                }
              )
            ))
          )
        err-not-found
      )
      err-not-found
    )
    
    (ok retention-ratio)
  )
)

;; =====================================================
;; READ-ONLY FUNCTIONS
;; =====================================================

;; Get course details for a specific user
(define-read-only (get-course-details (user principal) (course-id (string-ascii 100)))
  (map-get? courses { user: user, course-id: course-id })
)

;; Get retention ratio for a specific course
(define-read-only (get-retention-ratio (user principal) (course-id (string-ascii 100)))
  (match (map-get? courses { user: user, course-id: course-id })
    course-data (ok (get retention-ratio course-data))
    err-not-found
  )
)

;; Get user statistics
(define-read-only (get-user-stats (user principal))
  (map-get? user-stats { user: user })
)

;; Get global course statistics
(define-read-only (get-course-global-stats (course-id (string-ascii 100)))
  (map-get? course-global-stats { course-id: course-id })
)

;; Get platform-wide statistics
(define-read-only (get-platform-stats)
  (ok {
    total-courses: (var-get total-courses-tracked),
    total-users: (var-get total-users),
    platform-average: (var-get platform-average-retention)
  })
)

;; Check if course has been retention tested
(define-read-only (is-course-tested (user principal) (course-id (string-ascii 100)))
  (match (map-get? courses { user: user, course-id: course-id })
    course-data (ok (get is-retention-tested course-data))
    err-not-found
  )
)

