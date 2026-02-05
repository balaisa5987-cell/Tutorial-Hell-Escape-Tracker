;; title: portfolio-project-uniqueness-score
;; version: 1.0.0
;; summary: Calculates project uniqueness based on tutorial source popularity
;; description: Tracks how many developers built the same project from the same tutorial

;; =====================================================
;; CONSTANTS
;; =====================================================

(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-unauthorized (err u204))

;; Uniqueness score thresholds
(define-constant highly-unique-threshold u90)
(define-constant moderately-unique-threshold u70)
(define-constant common-threshold u50)
(define-constant tutorial-clone-threshold u30)

;; Project type badges
(define-constant badge-original u1)
(define-constant badge-unique-variation u2)
(define-constant badge-common-variation u3)
(define-constant badge-tutorial-clone u4)

;; Maximum score value
(define-constant max-uniqueness-score u100)

;; =====================================================
;; DATA VARIABLES
;; =====================================================

(define-data-var total-projects-registered uint u0)
(define-data-var total-unique-projects uint u0)
(define-data-var total-developers uint u0)

;; =====================================================
;; DATA MAPS
;; =====================================================

;; Track individual portfolio projects
(define-map portfolio-projects
  { developer: principal, project-id: (string-ascii 100) }
  {
    project-name: (string-utf8 200),
    tutorial-source: (string-utf8 300),
    implementation-hash: (string-ascii 64),
    registration-timestamp: uint,
    uniqueness-score: uint,
    badge-type: uint,
    is-original: bool
  }
)

;; Track tutorial source statistics
(define-map tutorial-stats
  { tutorial-source: (string-utf8 300) }
  {
    total-implementations: uint,
    unique-implementations: uint,
    common-project-names: (list 5 (string-utf8 200))
  }
)

;; Track project name frequency across tutorials
(define-map project-name-frequency
  { project-name: (string-utf8 200) }
  {
    implementation-count: uint,
    most-common-tutorial: (string-utf8 300),
    uniqueness-penalty: uint
  }
)

;; Developer portfolio statistics
(define-map developer-stats
  { developer: principal }
  {
    total-projects: uint,
    unique-projects: uint,
    average-uniqueness-score: uint,
    total-uniqueness-points: uint,
    original-projects-count: uint
  }
)

;; Track implementation patterns
(define-map implementation-patterns
  { implementation-hash: (string-ascii 64) }
  {
    occurrence-count: uint,
    first-developer: principal,
    source-tutorial: (string-utf8 300)
  }
)

;; =====================================================
;; PRIVATE FUNCTIONS
;; =====================================================

;; Calculate uniqueness score based on various factors
(define-private (calculate-uniqueness-score 
  (project-name (string-utf8 200))
  (tutorial-source (string-utf8 300))
  (implementation-hash (string-ascii 64))
)
  (let
    (
      (name-freq (default-to { implementation-count: u0, most-common-tutorial: u"", uniqueness-penalty: u0 }
                              (map-get? project-name-frequency { project-name: project-name })))
      (tutorial-data (default-to { total-implementations: u0, unique-implementations: u0, common-project-names: (list) }
                                  (map-get? tutorial-stats { tutorial-source: tutorial-source })))
      (impl-pattern (default-to { occurrence-count: u0, first-developer: contract-owner, source-tutorial: u"" }
                                (map-get? implementation-patterns { implementation-hash: implementation-hash })))
      
      ;; Calculate base score (starts at 100)
      (base-score max-uniqueness-score)
      
      ;; Penalty for common project names (0-40 points)
      (name-penalty (if (> (get implementation-count name-freq) u10)
                      u40
                      (if (> (get implementation-count name-freq) u5)
                        u25
                        (if (> (get implementation-count name-freq) u2)
                          u10
                          u0))))
      
      ;; Penalty for popular tutorials (0-30 points)
      (tutorial-penalty (if (> (get total-implementations tutorial-data) u50)
                          u30
                          (if (> (get total-implementations tutorial-data) u20)
                            u20
                            (if (> (get total-implementations tutorial-data) u10)
                              u10
                              u0))))
      
      ;; Penalty for duplicate implementations (0-30 points)
      (impl-penalty (if (> (get occurrence-count impl-pattern) u5)
                      u30
                      (if (> (get occurrence-count impl-pattern) u2)
                        u20
                        (if (> (get occurrence-count impl-pattern) u1)
                          u10
                          u0))))
      
      ;; Calculate final score
      (final-score (- base-score (+ (+ name-penalty tutorial-penalty) impl-penalty)))
    )
    ;; Ensure score doesn't go below 0
    (if (< final-score u0) u0 final-score)
  )
)

;; Determine badge type based on uniqueness score
(define-private (determine-badge-type (uniqueness-score uint))
  (if (>= uniqueness-score highly-unique-threshold)
    badge-original
    (if (>= uniqueness-score moderately-unique-threshold)
      badge-unique-variation
      (if (>= uniqueness-score common-threshold)
        badge-common-variation
        badge-tutorial-clone)))
)

;; Check if project is considered original
(define-private (is-original-project (uniqueness-score uint))
  (>= uniqueness-score highly-unique-threshold)
)

;; =====================================================
;; PUBLIC FUNCTIONS
;; =====================================================

;; Register a new portfolio project
(define-public (register-project
  (project-id (string-ascii 100))
  (project-name (string-utf8 200))
  (tutorial-source (string-utf8 300))
  (implementation-hash (string-ascii 64))
  (registration-timestamp uint)
)
  (let
    (
      (developer tx-sender)
      (project-key { developer: developer, project-id: project-id })
      (uniqueness-score (calculate-uniqueness-score project-name tutorial-source implementation-hash))
      (badge (determine-badge-type uniqueness-score))
      (is-original (is-original-project uniqueness-score))
    )
    ;; Validate inputs
    (asserts! (> (len project-id) u0) err-invalid-input)
    (asserts! (> (len project-name) u0) err-invalid-input)
    (asserts! (> (len tutorial-source) u0) err-invalid-input)
    (asserts! (> (len implementation-hash) u0) err-invalid-input)
    
    ;; Check if project already exists
    (asserts! (is-none (map-get? portfolio-projects project-key)) err-already-exists)
    
    ;; Store project data
    (map-set portfolio-projects
      project-key
      {
        project-name: project-name,
        tutorial-source: tutorial-source,
        implementation-hash: implementation-hash,
        registration-timestamp: registration-timestamp,
        uniqueness-score: uniqueness-score,
        badge-type: badge,
        is-original: is-original
      }
    )
    
    ;; Update project name frequency
    (match (map-get? project-name-frequency { project-name: project-name })
      existing-freq
        (map-set project-name-frequency
          { project-name: project-name }
          (merge existing-freq 
            { 
              implementation-count: (+ (get implementation-count existing-freq) u1),
              most-common-tutorial: tutorial-source
            }
          )
        )
      (map-set project-name-frequency
        { project-name: project-name }
        {
          implementation-count: u1,
          most-common-tutorial: tutorial-source,
          uniqueness-penalty: u0
        }
      )
    )
    
    ;; Update tutorial statistics
    (match (map-get? tutorial-stats { tutorial-source: tutorial-source })
      existing-tutorial
        (map-set tutorial-stats
          { tutorial-source: tutorial-source }
          (merge existing-tutorial
            {
              total-implementations: (+ (get total-implementations existing-tutorial) u1),
              unique-implementations: (if is-original 
                                        (+ (get unique-implementations existing-tutorial) u1)
                                        (get unique-implementations existing-tutorial))
            }
          )
        )
      (map-set tutorial-stats
        { tutorial-source: tutorial-source }
        {
          total-implementations: u1,
          unique-implementations: (if is-original u1 u0),
          common-project-names: (list)
        }
      )
    )
    
    ;; Update implementation patterns
    (match (map-get? implementation-patterns { implementation-hash: implementation-hash })
      existing-pattern
        (map-set implementation-patterns
          { implementation-hash: implementation-hash }
          (merge existing-pattern { occurrence-count: (+ (get occurrence-count existing-pattern) u1) })
        )
      (map-set implementation-patterns
        { implementation-hash: implementation-hash }
        {
          occurrence-count: u1,
          first-developer: developer,
          source-tutorial: tutorial-source
        }
      )
    )
    
    ;; Update developer statistics
    (match (map-get? developer-stats { developer: developer })
      existing-dev
        (let
          (
            (new-total-projects (+ (get total-projects existing-dev) u1))
            (new-unique-projects (if is-original (+ (get unique-projects existing-dev) u1) (get unique-projects existing-dev)))
            (new-total-points (+ (get total-uniqueness-points existing-dev) uniqueness-score))
            (new-average (/ new-total-points new-total-projects))
            (new-original-count (if is-original (+ (get original-projects-count existing-dev) u1) (get original-projects-count existing-dev)))
          )
          (map-set developer-stats
            { developer: developer }
            {
              total-projects: new-total-projects,
              unique-projects: new-unique-projects,
              average-uniqueness-score: new-average,
              total-uniqueness-points: new-total-points,
              original-projects-count: new-original-count
            }
          )
        )
      (begin
        (map-set developer-stats
          { developer: developer }
          {
            total-projects: u1,
            unique-projects: (if is-original u1 u0),
            average-uniqueness-score: uniqueness-score,
            total-uniqueness-points: uniqueness-score,
            original-projects-count: (if is-original u1 u0)
          }
        )
        (var-set total-developers (+ (var-get total-developers) u1))
      )
    )
    
    ;; Update global counters
    (var-set total-projects-registered (+ (var-get total-projects-registered) u1))
    (if is-original
      (var-set total-unique-projects (+ (var-get total-unique-projects) u1))
      true
    )
    
    (ok { uniqueness-score: uniqueness-score, badge-type: badge, is-original: is-original })
  )
)

;; =====================================================
;; READ-ONLY FUNCTIONS
;; =====================================================

;; Get project details
(define-read-only (get-project-details (developer principal) (project-id (string-ascii 100)))
  (map-get? portfolio-projects { developer: developer, project-id: project-id })
)

;; Get uniqueness score for a specific project
(define-read-only (get-uniqueness-score (developer principal) (project-id (string-ascii 100)))
  (match (map-get? portfolio-projects { developer: developer, project-id: project-id })
    project-data (ok (get uniqueness-score project-data))
    err-not-found
  )
)

;; Get tutorial statistics
(define-read-only (get-tutorial-stats (tutorial-source (string-utf8 300)))
  (map-get? tutorial-stats { tutorial-source: tutorial-source })
)

;; Get project name frequency data
(define-read-only (get-project-name-frequency (project-name (string-utf8 200)))
  (map-get? project-name-frequency { project-name: project-name })
)

;; Get developer statistics
(define-read-only (get-developer-stats (developer principal))
  (map-get? developer-stats { developer: developer })
)

;; Get platform-wide statistics
(define-read-only (get-platform-stats)
  (ok {
    total-projects: (var-get total-projects-registered),
    total-unique: (var-get total-unique-projects),
    total-developers: (var-get total-developers)
  })
)

;; Check if project is original
(define-read-only (is-project-original (developer principal) (project-id (string-ascii 100)))
  (match (map-get? portfolio-projects { developer: developer, project-id: project-id })
    project-data (ok (get is-original project-data))
    err-not-found
  )
)

;; Get badge type for project
(define-read-only (get-project-badge (developer principal) (project-id (string-ascii 100)))
  (match (map-get? portfolio-projects { developer: developer, project-id: project-id })
    project-data (ok (get badge-type project-data))
    err-not-found
  )
)

;; Get implementation pattern data
(define-read-only (get-implementation-pattern (implementation-hash (string-ascii 64)))
  (map-get? implementation-patterns { implementation-hash: implementation-hash })
)

