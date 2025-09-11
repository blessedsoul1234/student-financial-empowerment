;; ===============================================
;; FINANCIAL LITERACY AND MONEY MANAGEMENT EDUCATION
;; ===============================================
;; Smart contract for managing financial education curriculum, 
;; student progress tracking, and incentive systems.

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-STUDENT-NOT-FOUND (err u101))
(define-constant ERR-STUDENT-ALREADY-EXISTS (err u102))
(define-constant ERR-COURSE-NOT-FOUND (err u103))
(define-constant ERR-ALREADY-ENROLLED (err u104))
(define-constant ERR-NOT-ENROLLED (err u105))
(define-constant ERR-MODULE-NOT-FOUND (err u106))
(define-constant ERR-INSUFFICIENT-PROGRESS (err u107))
(define-constant ERR-ALREADY-COMPLETED (err u108))
(define-constant ERR-INVALID-SCORE (err u109))
(define-constant ERR-INSUFFICIENT-TOKENS (err u110))
(define-constant ERR-COURSE-ALREADY-EXISTS (err u111))
(define-constant ERR-INVALID-PARAMETERS (err u112))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant COMPLETION-REWARD u100) ;; Tokens awarded per module completion
(define-constant PERFECT-SCORE-BONUS u50) ;; Additional tokens for perfect scores
(define-constant CERTIFICATION-COST u500) ;; Token cost for course certification

;; Data variables
(define-data-var next-student-id uint u1)
(define-data-var next-course-id uint u1)
(define-data-var total-students uint u0)
(define-data-var total-courses uint u0)
(define-data-var total-completions uint u0)

;; Student profile structure
(define-map students 
  { student-id: uint }
  {
    name: (string-ascii 100),
    email: (string-ascii 100),
    registration-date: uint,
    total-tokens-earned: uint,
    courses-completed: uint,
    is-active: bool
  })

;; Course structure
(define-map courses
  { course-id: uint }
  {
    course-name: (string-ascii 100),
    description: (string-ascii 500),
    total-modules: uint,
    difficulty-level: uint, ;; 1-5 scale
    tokens-required: uint,
    is-active: bool,
    creator: principal
  })

;; Course enrollments
(define-map enrollments
  { student-id: uint, course-id: uint }
  {
    enrollment-date: uint,
    progress-percentage: uint,
    modules-completed: uint,
    average-score: uint,
    is-certified: bool,
    completion-date: (optional uint)
  })

;; Module completions
(define-map module-completions
  { student-id: uint, course-id: uint, module-name: (string-ascii 100) }
  {
    completion-date: uint,
    score: uint, ;; Out of 100
    attempts: uint,
    tokens-earned: uint
  })

;; Achievement system
(define-map achievements
  { student-id: uint, achievement-type: (string-ascii 50) }
  {
    earned-date: uint,
    description: (string-ascii 200),
    tokens-awarded: uint
  })

;; Student token balances
(define-map token-balances
  { student-id: uint }
  { balance: uint })

;; Course modules mapping
(define-map course-modules
  { course-id: uint, module-name: (string-ascii 100) }
  {
    module-order: uint,
    required-score: uint,
    token-reward: uint,
    prerequisites: (list 10 (string-ascii 100))
  })

;; ===============================================
;; PUBLIC FUNCTIONS - STUDENT MANAGEMENT
;; ===============================================

;; Register a new student
(define-public (register-student (name (string-ascii 100)) (email (string-ascii 100)))
  (let (
    (student-id (var-get next-student-id))
    (current-block-height block-height)
  )
    ;; Check if student already exists (simplified - just check if getting the student returns none)
    (asserts! (is-none (map-get? students { student-id: student-id })) ERR-STUDENT-ALREADY-EXISTS)
    
    ;; Validate input parameters
    (asserts! (and (> (len name) u0) (> (len email) u0)) ERR-INVALID-PARAMETERS)
    
    ;; Create student profile
    (map-set students
      { student-id: student-id }
      {
        name: name,
        email: email,
        registration-date: current-block-height,
        total-tokens-earned: u0,
        courses-completed: u0,
        is-active: true
      })
    
    ;; Initialize token balance
    (map-set token-balances
      { student-id: student-id }
      { balance: u1000 }) ;; Starting bonus tokens
    
    ;; Update counters
    (var-set next-student-id (+ student-id u1))
    (var-set total-students (+ (var-get total-students) u1))
    
    ;; Award registration achievement
    (map-set achievements
      { student-id: student-id, achievement-type: "registration" }
      {
        earned-date: current-block-height,
        description: "Successfully registered for financial literacy platform",
        tokens-awarded: u100
      })
    
    (ok student-id)))

;; Update student profile
(define-public (update-student-profile (student-id uint) (name (string-ascii 100)) (email (string-ascii 100)))
  (let (
    (student (unwrap! (map-get? students { student-id: student-id }) ERR-STUDENT-NOT-FOUND))
  )
    ;; Validate input
    (asserts! (and (> (len name) u0) (> (len email) u0)) ERR-INVALID-PARAMETERS)
    
    ;; Update student record
    (map-set students
      { student-id: student-id }
      (merge student {
        name: name,
        email: email
      }))
    
    (ok true)))

;; ===============================================
;; PUBLIC FUNCTIONS - COURSE MANAGEMENT
;; ===============================================

;; Create a new course
(define-public (create-course 
  (course-name (string-ascii 100))
  (description (string-ascii 500))
  (total-modules uint)
  (difficulty-level uint)
  (tokens-required uint))
  (let (
    (course-id (var-get next-course-id))
  )
    ;; Validate parameters
    (asserts! (and (> (len course-name) u0) (> total-modules u0)) ERR-INVALID-PARAMETERS)
    (asserts! (and (>= difficulty-level u1) (<= difficulty-level u5)) ERR-INVALID-PARAMETERS)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    ;; Create course
    (map-set courses
      { course-id: course-id }
      {
        course-name: course-name,
        description: description,
        total-modules: total-modules,
        difficulty-level: difficulty-level,
        tokens-required: tokens-required,
        is-active: true,
        creator: tx-sender
      })
    
    ;; Update counter
    (var-set next-course-id (+ course-id u1))
    (var-set total-courses (+ (var-get total-courses) u1))
    
    (ok course-id)))

;; Enroll student in course
(define-public (enroll-in-course (student-id uint) (course-id uint))
  (let (
    (student (unwrap! (map-get? students { student-id: student-id }) ERR-STUDENT-NOT-FOUND))
    (course (unwrap! (map-get? courses { course-id: course-id }) ERR-COURSE-NOT-FOUND))
    (token-balance (default-to { balance: u0 } (map-get? token-balances { student-id: student-id })))
    (current-block-height block-height)
  )
    ;; Check if already enrolled
    (asserts! (is-none (map-get? enrollments { student-id: student-id, course-id: course-id }))
              ERR-ALREADY-ENROLLED)
    
    ;; Check if student has enough tokens
    (asserts! (>= (get balance token-balance) (get tokens-required course))
              ERR-INSUFFICIENT-TOKENS)
    
    ;; Check if course is active
    (asserts! (get is-active course) ERR-COURSE-NOT-FOUND)
    
    ;; Deduct tokens
    (map-set token-balances
      { student-id: student-id }
      { balance: (- (get balance token-balance) (get tokens-required course)) })
    
    ;; Create enrollment record
    (map-set enrollments
      { student-id: student-id, course-id: course-id }
      {
        enrollment-date: current-block-height,
        progress-percentage: u0,
        modules-completed: u0,
        average-score: u0,
        is-certified: false,
        completion-date: none
      })
    
    (ok true)))

;; ===============================================
;; PUBLIC FUNCTIONS - MODULE COMPLETION
;; ===============================================

;; Complete a module
(define-public (complete-module 
  (student-id uint) 
  (course-id uint) 
  (module-name (string-ascii 100))
  (score uint))
  (let (
    (student (unwrap! (map-get? students { student-id: student-id }) ERR-STUDENT-NOT-FOUND))
    (course (unwrap! (map-get? courses { course-id: course-id }) ERR-COURSE-NOT-FOUND))
    (enrollment (unwrap! (map-get? enrollments { student-id: student-id, course-id: course-id })
                         ERR-NOT-ENROLLED))
    (current-balance (default-to { balance: u0 } (map-get? token-balances { student-id: student-id })))
    (current-block-height block-height)
    (tokens-to-award (if (>= score u100) (+ COMPLETION-REWARD PERFECT-SCORE-BONUS) COMPLETION-REWARD))
  )
    ;; Validate score
    (asserts! (and (>= score u0) (<= score u100)) ERR-INVALID-SCORE)
    
    ;; Check if already completed
    (asserts! (is-none (map-get? module-completions 
                                 { student-id: student-id, course-id: course-id, module-name: module-name }))
              ERR-ALREADY-COMPLETED)
    
    ;; Record module completion
    (map-set module-completions
      { student-id: student-id, course-id: course-id, module-name: module-name }
      {
        completion-date: current-block-height,
        score: score,
        attempts: u1,
        tokens-earned: tokens-to-award
      })
    
    ;; Award tokens
    (map-set token-balances
      { student-id: student-id }
      { balance: (+ (get balance current-balance) tokens-to-award) })
    
    ;; Update enrollment progress
    (let (
      (new-modules-completed (+ (get modules-completed enrollment) u1))
      (new-progress (/ (* new-modules-completed u100) (get total-modules course)))
    )
      (map-set enrollments
        { student-id: student-id, course-id: course-id }
        (merge enrollment {
          modules-completed: new-modules-completed,
          progress-percentage: new-progress
        }))
      
      ;; Check for course completion
      (if (>= new-modules-completed (get total-modules course))
        (begin
          (map-set enrollments
            { student-id: student-id, course-id: course-id }
            (merge enrollment {
              completion-date: (some current-block-height),
              progress-percentage: u100
            }))
          
          ;; Update student record
          (map-set students
            { student-id: student-id }
            (merge student {
              courses-completed: (+ (get courses-completed student) u1),
              total-tokens-earned: (+ (get total-tokens-earned student) tokens-to-award)
            }))
          
          ;; Award completion achievement
          (map-set achievements
            { student-id: student-id, achievement-type: "course-completion" }
            {
              earned-date: current-block-height,
              description: (get course-name course),
              tokens-awarded: u200
            }))
        true
      )
    )
    
    (var-set total-completions (+ (var-get total-completions) u1))
    (ok tokens-to-award)))

;; ===============================================
;; PUBLIC FUNCTIONS - CERTIFICATION
;; ===============================================

;; Get course certification
(define-public (get-certification (student-id uint) (course-id uint))
  (let (
    (enrollment (unwrap! (map-get? enrollments { student-id: student-id, course-id: course-id })
                         ERR-NOT-ENROLLED))
    (current-balance (default-to { balance: u0 } (map-get? token-balances { student-id: student-id })))
    (course (unwrap! (map-get? courses { course-id: course-id }) ERR-COURSE-NOT-FOUND))
  )
    ;; Check if course is completed
    (asserts! (>= (get progress-percentage enrollment) u100) ERR-INSUFFICIENT-PROGRESS)
    
    ;; Check if not already certified
    (asserts! (not (get is-certified enrollment)) ERR-ALREADY-COMPLETED)
    
    ;; Check token balance
    (asserts! (>= (get balance current-balance) CERTIFICATION-COST) ERR-INSUFFICIENT-TOKENS)
    
    ;; Deduct certification cost
    (map-set token-balances
      { student-id: student-id }
      { balance: (- (get balance current-balance) CERTIFICATION-COST) })
    
    ;; Update enrollment with certification
    (map-set enrollments
      { student-id: student-id, course-id: course-id }
      (merge enrollment { is-certified: true }))
    
    ;; Award certification achievement
    (map-set achievements
      { student-id: student-id, achievement-type: "certification" }
      {
        earned-date: block-height,
        description: (get course-name course),
        tokens-awarded: u300
      })
    
    (ok true)))

;; ===============================================
;; READ ONLY FUNCTIONS
;; ===============================================

;; Get student profile
(define-read-only (get-student-profile (student-id uint))
  (map-get? students { student-id: student-id }))

;; Get course details
(define-read-only (get-course-details (course-id uint))
  (map-get? courses { course-id: course-id }))

;; Get enrollment details
(define-read-only (get-enrollment-details (student-id uint) (course-id uint))
  (map-get? enrollments { student-id: student-id, course-id: course-id }))

;; Get token balance
(define-read-only (get-token-balance (student-id uint))
  (default-to { balance: u0 } (map-get? token-balances { student-id: student-id })))

;; Get student achievements
(define-read-only (get-student-achievements (student-id uint) (achievement-type (string-ascii 50)))
  (map-get? achievements { student-id: student-id, achievement-type: achievement-type }))

;; Get module completion
(define-read-only (get-module-completion (student-id uint) (course-id uint) (module-name (string-ascii 100)))
  (map-get? module-completions { student-id: student-id, course-id: course-id, module-name: module-name }))

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-students: (var-get total-students),
    total-courses: (var-get total-courses),
    total-completions: (var-get total-completions)
  })


;; title: financial-literacy-and-money-management-education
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

