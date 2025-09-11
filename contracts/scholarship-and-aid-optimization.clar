;; ===============================================
;; SCHOLARSHIP AND AID OPTIMIZATION
;; ===============================================
;; Smart contract for managing scholarship funds, applications,
;; automated matching, and transparent distribution.

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-STUDENT-NOT-FOUND (err u201))
(define-constant ERR-FUND-NOT-FOUND (err u202))
(define-constant ERR-APPLICATION-NOT-FOUND (err u203))
(define-constant ERR-FUND-INACTIVE (err u204))
(define-constant ERR-INSUFFICIENT-FUNDS (err u205))
(define-constant ERR-INVALID-GPA (err u206))
(define-constant ERR-ALREADY-APPLIED (err u207))
(define-constant ERR-APPLICATION-DEADLINE-PASSED (err u208))
(define-constant ERR-INVALID-PARAMETERS (err u209))
(define-constant ERR-FUND-ALREADY-EXISTS (err u210))
(define-constant ERR-DISTRIBUTION-NOT-READY (err u211))
(define-constant ERR-AWARD-ALREADY-DISTRIBUTED (err u212))
(define-constant ERR-MINIMUM-SCORE-NOT-MET (err u213))
(define-constant ERR-INVALID-CRITERIA (err u214))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-GPA u250) ;; Minimum GPA (2.5 * 100 for precision)
(define-constant MAX-GPA u400) ;; Maximum GPA (4.0 * 100 for precision)
(define-constant PROCESSING-FEE u50) ;; Fee for processing applications
(define-constant MIN-SCHOLARSHIP-AMOUNT u10000) ;; Minimum scholarship amount (100 STX)
(define-constant APPLICATION-WINDOW u1440) ;; Application window in blocks (~10 days)

;; Data variables
(define-data-var next-fund-id uint u1)
(define-data-var next-application-id uint u1)
(define-data-var total-funds-created uint u0)
(define-data-var total-applications uint u0)
(define-data-var total-distributed-amount uint u0)
(define-data-var platform-fee-balance uint u0)

;; Scholarship fund structure
(define-map scholarship-funds
  { fund-id: uint }
  {
    fund-name: (string-ascii 200),
    description: (string-ascii 500),
    donor: principal,
    total-amount: uint,
    distributed-amount: uint,
    remaining-amount: uint,
    number-of-awards: uint,
    awarded-count: uint,
    min-gpa: uint,
    application-deadline: uint,
    distribution-date: uint,
    is-active: bool,
    criteria-weights: { gpa: uint, financial-need: uint, extracurricular: uint, essay: uint },
    creation-date: uint
  })

;; Student profile for scholarship applications
(define-map student-profiles
  { student-id: uint }
  {
    name: (string-ascii 100),
    email: (string-ascii 100),
    university: (string-ascii 100),
    year-of-study: uint,
    major: (string-ascii 100),
    registration-date: uint,
    is-verified: bool
  })

;; Scholarship applications
(define-map applications
  { application-id: uint }
  {
    student-id: uint,
    fund-id: uint,
    gpa: uint, ;; GPA * 100 for precision (e.g., 3.75 = 375)
    financial-need-score: uint, ;; 1-100 scale
    extracurricular-score: uint, ;; 1-100 scale
    essay-score: uint, ;; 1-100 scale
    total-score: uint,
    application-date: uint,
    status: (string-ascii 20), ;; "pending", "approved", "rejected", "awarded"
    documents: (list 5 (string-ascii 200)), ;; Document hashes/references
    reviewer-notes: (string-ascii 500)
  })

;; Fund contributions tracking
(define-map fund-contributions
  { fund-id: uint, contributor: principal }
  {
    amount: uint,
    contribution-date: uint,
    is-anonymous: bool
  })

;; Award distributions
(define-map award-distributions
  { fund-id: uint, student-id: uint }
  {
    amount-awarded: uint,
    distribution-date: uint,
    distribution-tx: (optional (buff 32)),
    is-distributed: bool
  })

;; Application scoring history
(define-map scoring-history
  { application-id: uint, reviewer: principal }
  {
    gpa-score: uint,
    financial-need-score: uint,
    extracurricular-score: uint,
    essay-score: uint,
    total-score: uint,
    review-date: uint,
    comments: (string-ascii 300)
  })

;; Donor reputation system
(define-map donor-reputation
  { donor: principal }
  {
    total-donated: uint,
    funds-created: uint,
    successful-distributions: uint,
    reputation-score: uint,
    join-date: uint
  })

;; ===============================================
;; PUBLIC FUNCTIONS - FUND MANAGEMENT
;; ===============================================

;; Create a new scholarship fund
(define-public (create-scholarship-fund
  (fund-name (string-ascii 200))
  (description (string-ascii 500))
  (total-amount uint)
  (number-of-awards uint)
  (min-gpa uint)
  (application-deadline uint)
  (gpa-weight uint)
  (financial-need-weight uint)
  (extracurricular-weight uint)
  (essay-weight uint))
  (let (
    (fund-id (var-get next-fund-id))
    (current-block-height block-height)
    (total-weight (+ gpa-weight (+ financial-need-weight (+ extracurricular-weight essay-weight))))
  )
    ;; Validate parameters
    (asserts! (and (> (len fund-name) u0) (> total-amount MIN-SCHOLARSHIP-AMOUNT)) ERR-INVALID-PARAMETERS)
    (asserts! (and (> number-of-awards u0) (>= min-gpa MIN-GPA) (<= min-gpa MAX-GPA)) ERR-INVALID-PARAMETERS)
    (asserts! (> application-deadline current-block-height) ERR-INVALID-PARAMETERS)
    (asserts! (is-eq total-weight u100) ERR-INVALID-CRITERIA) ;; Weights must sum to 100
    
    ;; Create fund record
    (map-set scholarship-funds
      { fund-id: fund-id }
      {
        fund-name: fund-name,
        description: description,
        donor: tx-sender,
        total-amount: total-amount,
        distributed-amount: u0,
        remaining-amount: total-amount,
        number-of-awards: number-of-awards,
        awarded-count: u0,
        min-gpa: min-gpa,
        application-deadline: application-deadline,
        distribution-date: (+ application-deadline APPLICATION-WINDOW),
        is-active: true,
        criteria-weights: {
          gpa: gpa-weight,
          financial-need: financial-need-weight,
          extracurricular: extracurricular-weight,
          essay: essay-weight
        },
        creation-date: current-block-height
      })
    
    ;; Track fund contribution
    (map-set fund-contributions
      { fund-id: fund-id, contributor: tx-sender }
      {
        amount: total-amount,
        contribution-date: current-block-height,
        is-anonymous: false
      })
    
    ;; Update donor reputation
    (let (
      (current-reputation (default-to 
        { total-donated: u0, funds-created: u0, successful-distributions: u0, reputation-score: u0, join-date: current-block-height }
        (map-get? donor-reputation { donor: tx-sender })))
    )
      (map-set donor-reputation
        { donor: tx-sender }
        {
          total-donated: (+ (get total-donated current-reputation) total-amount),
          funds-created: (+ (get funds-created current-reputation) u1),
          successful-distributions: (get successful-distributions current-reputation),
          reputation-score: (+ (get reputation-score current-reputation) u10), ;; Base reputation increase
          join-date: (get join-date current-reputation)
        }))
    
    ;; Update counters
    (var-set next-fund-id (+ fund-id u1))
    (var-set total-funds-created (+ (var-get total-funds-created) u1))
    
    (ok fund-id)))

;; Add additional funding to existing scholarship
(define-public (contribute-to-fund (fund-id uint) (amount uint))
  (let (
    (fund (unwrap! (map-get? scholarship-funds { fund-id: fund-id }) ERR-FUND-NOT-FOUND))
    (current-block-height block-height)
  )
    ;; Validate fund is active and accepting contributions
    (asserts! (get is-active fund) ERR-FUND-INACTIVE)
    (asserts! (> current-block-height (get application-deadline fund)) ERR-APPLICATION-DEADLINE-PASSED)
    (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
    
    ;; Update fund amounts
    (map-set scholarship-funds
      { fund-id: fund-id }
      (merge fund {
        total-amount: (+ (get total-amount fund) amount),
        remaining-amount: (+ (get remaining-amount fund) amount)
      }))
    
    ;; Record contribution
    (map-set fund-contributions
      { fund-id: fund-id, contributor: tx-sender }
      {
        amount: amount,
        contribution-date: current-block-height,
        is-anonymous: false
      })
    
    (ok true)))

;; ===============================================
;; PUBLIC FUNCTIONS - STUDENT APPLICATIONS
;; ===============================================

;; Register student profile
(define-public (register-student-profile
  (student-id uint)
  (name (string-ascii 100))
  (email (string-ascii 100))
  (university (string-ascii 100))
  (year-of-study uint)
  (major (string-ascii 100)))
  (let (
    (current-block-height block-height)
  )
    ;; Validate parameters
    (asserts! (and (> (len name) u0) (> (len email) u0) (> (len university) u0)) ERR-INVALID-PARAMETERS)
    (asserts! (and (>= year-of-study u1) (<= year-of-study u6)) ERR-INVALID-PARAMETERS) ;; 1-6 years
    
    ;; Create or update student profile
    (map-set student-profiles
      { student-id: student-id }
      {
        name: name,
        email: email,
        university: university,
        year-of-study: year-of-study,
        major: major,
        registration-date: current-block-height,
        is-verified: false
      })
    
    (ok true)))

;; Submit scholarship application
(define-public (apply-for-scholarship
  (student-id uint)
  (fund-id uint)
  (gpa uint)
  (financial-need-score uint)
  (extracurricular-score uint)
  (essay-score uint)
  (documents (list 5 (string-ascii 200))))
  (let (
    (application-id (var-get next-application-id))
    (fund (unwrap! (map-get? scholarship-funds { fund-id: fund-id }) ERR-FUND-NOT-FOUND))
    (student (unwrap! (map-get? student-profiles { student-id: student-id }) ERR-STUDENT-NOT-FOUND))
    (current-block-height block-height)
    (weights (get criteria-weights fund))
  )
    ;; Validate application parameters
    (asserts! (get is-active fund) ERR-FUND-INACTIVE)
    (asserts! (< current-block-height (get application-deadline fund)) ERR-APPLICATION-DEADLINE-PASSED)
    (asserts! (>= gpa (get min-gpa fund)) ERR-INVALID-GPA)
    (asserts! (and (>= financial-need-score u0) (<= financial-need-score u100)) ERR-INVALID-PARAMETERS)
    (asserts! (and (>= extracurricular-score u0) (<= extracurricular-score u100)) ERR-INVALID-PARAMETERS)
    (asserts! (and (>= essay-score u0) (<= essay-score u100)) ERR-INVALID-PARAMETERS)
    
    ;; Check for duplicate applications (check if application already exists)
    (asserts! (is-none (map-get? applications { application-id: application-id })) ERR-ALREADY-APPLIED)
    
    ;; Calculate weighted total score
    (let (
      (gpa-normalized (/ (* gpa u100) MAX-GPA)) ;; Normalize GPA to 0-100 scale
      (total-score (+ 
        (/ (* gpa-normalized (get gpa weights)) u100)
        (+ (/ (* financial-need-score (get financial-need weights)) u100)
           (+ (/ (* extracurricular-score (get extracurricular weights)) u100)
              (/ (* essay-score (get essay weights)) u100)))))
    )
      ;; Create application record
      (map-set applications
        { application-id: application-id }
        {
          student-id: student-id,
          fund-id: fund-id,
          gpa: gpa,
          financial-need-score: financial-need-score,
          extracurricular-score: extracurricular-score,
          essay-score: essay-score,
          total-score: total-score,
          application-date: current-block-height,
          status: "pending",
          documents: documents,
          reviewer-notes: ""
        })
      
      ;; Update counters
      (var-set next-application-id (+ application-id u1))
      (var-set total-applications (+ (var-get total-applications) u1))
      
      (ok application-id))))

;; ===============================================
;; PUBLIC FUNCTIONS - AWARD DISTRIBUTION
;; ===============================================

;; Process fund distribution (automated selection)
(define-public (process-fund-distribution (fund-id uint))
  (let (
    (fund (unwrap! (map-get? scholarship-funds { fund-id: fund-id }) ERR-FUND-NOT-FOUND))
    (current-block-height block-height)
  )
    ;; Validate distribution timing
    (asserts! (>= current-block-height (get distribution-date fund)) ERR-DISTRIBUTION-NOT-READY)
    (asserts! (get is-active fund) ERR-FUND-INACTIVE)
    (asserts! (is-eq tx-sender (get donor fund)) ERR-NOT-AUTHORIZED)
    
    ;; This function would typically integrate with off-chain scoring
    ;; For now, we'll mark it as ready for manual award selection
    (map-set scholarship-funds
      { fund-id: fund-id }
      (merge fund {
        is-active: false ;; Mark as processing complete
      }))
    
    (ok true)))

;; Award scholarship to specific student
(define-public (award-scholarship (fund-id uint) (student-id uint) (amount uint))
  (let (
    (fund (unwrap! (map-get? scholarship-funds { fund-id: fund-id }) ERR-FUND-NOT-FOUND))
    (current-block-height block-height)
  )
    ;; Validate authorization
    (asserts! (is-eq tx-sender (get donor fund)) ERR-NOT-AUTHORIZED)
    
    ;; Validate award parameters
    (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
    (asserts! (>= (get remaining-amount fund) amount) ERR-INSUFFICIENT-FUNDS)
    (asserts! (< (get awarded-count fund) (get number-of-awards fund)) ERR-INVALID-PARAMETERS)
    
    ;; Check if already awarded
    (asserts! (is-none (map-get? award-distributions { fund-id: fund-id, student-id: student-id }))
              ERR-AWARD-ALREADY-DISTRIBUTED)
    
    ;; Create award distribution record
    (map-set award-distributions
      { fund-id: fund-id, student-id: student-id }
      {
        amount-awarded: amount,
        distribution-date: current-block-height,
        distribution-tx: none,
        is-distributed: true
      })
    
    ;; Update fund amounts
    (map-set scholarship-funds
      { fund-id: fund-id }
      (merge fund {
        distributed-amount: (+ (get distributed-amount fund) amount),
        remaining-amount: (- (get remaining-amount fund) amount),
        awarded-count: (+ (get awarded-count fund) u1)
      }))
    
    ;; Update platform statistics
    (var-set total-distributed-amount (+ (var-get total-distributed-amount) amount))
    
    ;; Update donor reputation
    (let (
      (current-reputation (unwrap! (map-get? donor-reputation { donor: (get donor fund) })
                                   ERR-NOT-AUTHORIZED))
    )
      (map-set donor-reputation
        { donor: (get donor fund) }
        (merge current-reputation {
          successful-distributions: (+ (get successful-distributions current-reputation) u1),
          reputation-score: (+ (get reputation-score current-reputation) u5)
        })))
    
    (ok amount)))

;; ===============================================
;; PUBLIC FUNCTIONS - APPLICATION REVIEW
;; ===============================================

;; Review and score application (for authorized reviewers)
(define-public (review-application
  (application-id uint)
  (gpa-score uint)
  (financial-need-score uint)
  (extracurricular-score uint)
  (essay-score uint)
  (comments (string-ascii 300)))
  (let (
    (application (unwrap! (map-get? applications { application-id: application-id }) ERR-APPLICATION-NOT-FOUND))
    (fund (unwrap! (map-get? scholarship-funds { fund-id: (get fund-id application) }) ERR-FUND-NOT-FOUND))
    (current-block-height block-height)
    (total-score (/ (+ gpa-score (+ financial-need-score (+ extracurricular-score essay-score))) u4))
  )
    ;; Validate reviewer authorization (fund donor or contract owner)
    (asserts! (or (is-eq tx-sender (get donor fund)) (is-eq tx-sender CONTRACT-OWNER))
              ERR-NOT-AUTHORIZED)
    
    ;; Validate scores
    (asserts! (and (<= gpa-score u100) (<= financial-need-score u100)
                   (<= extracurricular-score u100) (<= essay-score u100))
              ERR-INVALID-PARAMETERS)
    
    ;; Record scoring history
    (map-set scoring-history
      { application-id: application-id, reviewer: tx-sender }
      {
        gpa-score: gpa-score,
        financial-need-score: financial-need-score,
        extracurricular-score: extracurricular-score,
        essay-score: essay-score,
        total-score: total-score,
        review-date: current-block-height,
        comments: comments
      })
    
    ;; Update application with review
    (map-set applications
      { application-id: application-id }
      (merge application {
        total-score: total-score,
        status: "reviewed",
        reviewer-notes: comments
      }))
    
    (ok total-score)))

;; ===============================================
;; READ ONLY FUNCTIONS
;; ===============================================

;; Get scholarship fund details
(define-read-only (get-fund-details (fund-id uint))
  (map-get? scholarship-funds { fund-id: fund-id }))

;; Get student profile
(define-read-only (get-student-profile (student-id uint))
  (map-get? student-profiles { student-id: student-id }))

;; Get application details
(define-read-only (get-application-details (application-id uint))
  (map-get? applications { application-id: application-id }))

;; Get award distribution details
(define-read-only (get-award-details (fund-id uint) (student-id uint))
  (map-get? award-distributions { fund-id: fund-id, student-id: student-id }))

;; Get fund contribution details
(define-read-only (get-contribution-details (fund-id uint) (contributor principal))
  (map-get? fund-contributions { fund-id: fund-id, contributor: contributor }))

;; Get donor reputation
(define-read-only (get-donor-reputation (donor principal))
  (map-get? donor-reputation { donor: donor }))

;; Get platform statistics
(define-read-only (get-platform-statistics)
  {
    total-funds-created: (var-get total-funds-created),
    total-applications: (var-get total-applications),
    total-distributed-amount: (var-get total-distributed-amount),
    platform-fee-balance: (var-get platform-fee-balance)
  })

;; Calculate application score preview
(define-read-only (calculate-score-preview
  (fund-id uint)
  (gpa uint)
  (financial-need-score uint)
  (extracurricular-score uint)
  (essay-score uint))
  (let (
    (fund (unwrap! (map-get? scholarship-funds { fund-id: fund-id }) (err u404)))
    (weights (get criteria-weights fund))
    (gpa-normalized (/ (* gpa u100) MAX-GPA))
  )
    (ok (+ 
      (/ (* gpa-normalized (get gpa weights)) u100)
      (+ (/ (* financial-need-score (get financial-need weights)) u100)
         (+ (/ (* extracurricular-score (get extracurricular weights)) u100)
            (/ (* essay-score (get essay weights)) u100)))))))


;; title: scholarship-and-aid-optimization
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

