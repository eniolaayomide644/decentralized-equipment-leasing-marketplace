;; Decentralized Equipment Leasing Marketplace
;; A comprehensive smart contract for managing industrial equipment leasing
;; including equipment registration, booking, payments, and utilization tracking

;; ===== CONSTANTS =====

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-EQUIPMENT-NOT-FOUND (err u101))
(define-constant ERR-EQUIPMENT-UNAVAILABLE (err u102))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u103))
(define-constant ERR-INVALID-DATES (err u104))
(define-constant ERR-LEASE-NOT-FOUND (err u105))
(define-constant ERR-LEASE-EXPIRED (err u106))
(define-constant ERR-EQUIPMENT-NOT-OWNED (err u107))
(define-constant ERR-INVALID-PARAMETERS (err u108))
(define-constant ERR-LEASE-ALREADY-ACTIVE (err u109))
(define-constant ERR-INSUFFICIENT-DEPOSIT (err u110))
(define-constant ERR-EQUIPMENT-IN-USE (err u111))
(define-constant ERR-MAINTENANCE-REQUIRED (err u112))
(define-constant ERR-INVALID-CONDITION (err u113))
(define-constant ERR-PAYMENT-FAILED (err u114))
(define-constant ERR-DISPUTE-ACTIVE (err u115))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant PLATFORM-FEE u5) ;; 5% platform fee
(define-constant MIN-LEASE-DURATION u1) ;; 1 block minimum
(define-constant MAX-LEASE-DURATION u144000) ;; ~100 days in blocks
(define-constant SECURITY-DEPOSIT-PERCENT u20) ;; 20% security deposit
(define-constant MAINTENANCE-THRESHOLD u80) ;; 80% condition threshold

;; Equipment categories
(define-constant CATEGORY-CONSTRUCTION u1)
(define-constant CATEGORY-MANUFACTURING u2)
(define-constant CATEGORY-TRANSPORTATION u3)
(define-constant CATEGORY-AGRICULTURAL u4)
(define-constant CATEGORY-MEDICAL u5)
(define-constant CATEGORY-TECHNOLOGY u6)

;; Equipment condition states
(define-constant CONDITION-EXCELLENT u100)
(define-constant CONDITION-GOOD u80)
(define-constant CONDITION-FAIR u60)
(define-constant CONDITION-POOR u40)
(define-constant CONDITION-MAINTENANCE u20)

;; Lease status types
(define-constant STATUS-PENDING u1)
(define-constant STATUS-ACTIVE u2)
(define-constant STATUS-COMPLETED u3)
(define-constant STATUS-CANCELLED u4)
(define-constant STATUS-DISPUTED u5)

;; ===== DATA VARIABLES =====

(define-data-var next-equipment-id uint u1)
(define-data-var next-lease-id uint u1)
(define-data-var platform-treasury principal CONTRACT-OWNER)
(define-data-var total-equipment-registered uint u0)
(define-data-var total-leases-completed uint u0)
(define-data-var total-platform-revenue uint u0)

;; ===== DATA MAPS =====

;; Equipment registry
(define-map equipment-registry
    { equipment-id: uint }
    {
        owner: principal,
        name: (string-ascii 100),
        category: uint,
        description: (string-ascii 500),
        daily-rate: uint,
        security-deposit: uint,
        condition: uint,
        location: (string-ascii 200),
        specifications: (string-ascii 1000),
        maintenance-due: uint,
        total-revenue: uint,
        utilization-hours: uint,
        is-active: bool,
        created-at: uint,
        last-maintained: uint
    }
)

;; Equipment availability tracking
(define-map equipment-availability
    { equipment-id: uint }
    {
        is-available: bool,
        current-lease-id: (optional uint),
        next-available-block: uint,
        maintenance-scheduled: bool,
        booking-calendar: (list 100 uint)
    }
)

;; Lease agreements
(define-map lease-agreements
    { lease-id: uint }
    {
        equipment-id: uint,
        lessor: principal,
        lessee: principal,
        daily-rate: uint,
        security-deposit: uint,
        start-block: uint,
        end-block: uint,
        total-cost: uint,
        status: uint,
        payment-made: uint,
        deposit-held: uint,
        created-at: uint,
        actual-start: (optional uint),
        actual-end: (optional uint)
    }
)

;; Equipment reviews and ratings
(define-map equipment-reviews
    { equipment-id: uint, reviewer: principal }
    {
        rating: uint,
        review-text: (string-ascii 500),
        lease-id: uint,
        created-at: uint,
        verified: bool
    }
)

;; User profiles and reputation
(define-map user-profiles
    { user: principal }
    {
        reputation-score: uint,
        total-leases-as-lessor: uint,
        total-leases-as-lessee: uint,
        total-revenue-earned: uint,
        total-amount-spent: uint,
        disputes-raised: uint,
        disputes-resolved: uint,
        is-verified: bool,
        joined-at: uint
    }
)

;; Equipment utilization analytics
(define-map utilization-analytics
    { equipment-id: uint }
    {
        total-lease-days: uint,
        total-downtime-days: uint,
        peak-demand-periods: (list 10 uint),
        average-daily-rate: uint,
        revenue-trend: (list 12 uint),
        condition-history: (list 20 uint)
    }
)

;; Payment escrow for active leases
(define-map payment-escrow
    { lease-id: uint }
    {
        total-amount: uint,
        deposit-amount: uint,
        platform-fee: uint,
        lessor-amount: uint,
        is-released: bool,
        release-conditions-met: bool
    }
)

;; Maintenance scheduling and tracking
(define-map maintenance-schedule
    { equipment-id: uint }
    {
        next-maintenance-block: uint,
        maintenance-provider: (optional principal),
        estimated-duration: uint,
        maintenance-cost: uint,
        maintenance-type: (string-ascii 100),
        is-emergency: bool
    }
)

;; Dispute resolution system
(define-map dispute-cases
    { dispute-id: uint }
    {
        lease-id: uint,
        complainant: principal,
        respondent: principal,
        dispute-type: (string-ascii 100),
        description: (string-ascii 1000),
        evidence-hash: (string-ascii 64),
        arbitrator: (optional principal),
        resolution: (optional (string-ascii 500)),
        status: uint,
        created-at: uint,
        resolved-at: (optional uint)
    }
)

;; ===== PRIVATE HELPER FUNCTIONS =====

(define-private (calculate-platform-fee (amount uint))
    (/ (* amount PLATFORM-FEE) u100))

(define-private (calculate-security-deposit (daily-rate uint) (duration uint))
    (/ (* daily-rate duration SECURITY-DEPOSIT-PERCENT) u100))

(define-private (is-valid-date-range (start-block uint) (end-block uint))
    (and 
        (> start-block block-height)
        (> end-block start-block)
        (<= (- end-block start-block) MAX-LEASE-DURATION)
        (>= (- end-block start-block) MIN-LEASE-DURATION)))

(define-private (update-user-reputation (user principal) (is-positive bool))
    (let ((current-profile (default-to 
            { reputation-score: u50, total-leases-as-lessor: u0, total-leases-as-lessee: u0,
              total-revenue-earned: u0, total-amount-spent: u0, disputes-raised: u0,
              disputes-resolved: u0, is-verified: false, joined-at: block-height }
            (map-get? user-profiles { user: user }))))
        (map-set user-profiles { user: user }
            (merge current-profile {
                reputation-score: (if is-positive 
                    (+ (get reputation-score current-profile) u5)
                    (if (> (get reputation-score current-profile) u5)
                        (- (get reputation-score current-profile) u5)
                        u0))
            }))))

(define-private (equipment-meets-condition-threshold (equipment-id uint))
    (match (map-get? equipment-registry { equipment-id: equipment-id })
        equipment-data (>= (get condition equipment-data) MAINTENANCE-THRESHOLD)
        false))

;; ===== PUBLIC FUNCTIONS =====

;; Equipment registration and management
(define-public (register-equipment 
    (name (string-ascii 100))
    (category uint)
    (description (string-ascii 500))
    (daily-rate uint)
    (location (string-ascii 200))
    (specifications (string-ascii 1000)))
    (let ((equipment-id (var-get next-equipment-id))
          (security-deposit (* daily-rate SECURITY-DEPOSIT-PERCENT)))
        (asserts! (> daily-rate u0) ERR-INVALID-PARAMETERS)
        (asserts! (<= category CATEGORY-TECHNOLOGY) ERR-INVALID-PARAMETERS)
        
        ;; Register equipment
        (map-set equipment-registry { equipment-id: equipment-id }
            {
                owner: tx-sender,
                name: name,
                category: category,
                description: description,
                daily-rate: daily-rate,
                security-deposit: (/ security-deposit u100),
                condition: CONDITION-EXCELLENT,
                location: location,
                specifications: specifications,
                maintenance-due: (+ block-height u14400), ;; 10 days from now
                total-revenue: u0,
                utilization-hours: u0,
                is-active: true,
                created-at: block-height,
                last-maintained: block-height
            })
        
        ;; Initialize availability
        (map-set equipment-availability { equipment-id: equipment-id }
            {
                is-available: true,
                current-lease-id: none,
                next-available-block: block-height,
                maintenance-scheduled: false,
                booking-calendar: (list)
            })
        
        ;; Initialize analytics
        (map-set utilization-analytics { equipment-id: equipment-id }
            {
                total-lease-days: u0,
                total-downtime-days: u0,
                peak-demand-periods: (list),
                average-daily-rate: daily-rate,
                revenue-trend: (list),
                condition-history: (list CONDITION-EXCELLENT)
            })
        
        ;; Update counters
        (var-set next-equipment-id (+ equipment-id u1))
        (var-set total-equipment-registered (+ (var-get total-equipment-registered) u1))
        
        ;; Initialize user profile if needed
        (if (is-none (map-get? user-profiles { user: tx-sender }))
            (map-set user-profiles { user: tx-sender }
                {
                    reputation-score: u50,
                    total-leases-as-lessor: u0,
                    total-leases-as-lessee: u0,
                    total-revenue-earned: u0,
                    total-amount-spent: u0,
                    disputes-raised: u0,
                    disputes-resolved: u0,
                    is-verified: false,
                    joined-at: block-height
                })
            true)
        
        (print { event: "equipment-registered", equipment-id: equipment-id, owner: tx-sender })
        (ok equipment-id)))

;; Update equipment details
(define-public (update-equipment-details
    (equipment-id uint)
    (daily-rate uint)
    (location (string-ascii 200))
    (is-active bool))
    (let ((equipment-data (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR-EQUIPMENT-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get owner equipment-data)) ERR-NOT-AUTHORIZED)
        (asserts! (> daily-rate u0) ERR-INVALID-PARAMETERS)
        
        ;; Check if equipment is currently leased
        (let ((availability (unwrap! (map-get? equipment-availability { equipment-id: equipment-id }) ERR-EQUIPMENT-NOT-FOUND)))
            (asserts! (get is-available availability) ERR-EQUIPMENT-IN-USE))
        
        ;; Update equipment data
        (map-set equipment-registry { equipment-id: equipment-id }
            (merge equipment-data {
                daily-rate: daily-rate,
                location: location,
                is-active: is-active
            }))
        
        (print { event: "equipment-updated", equipment-id: equipment-id, owner: tx-sender })
        (ok true)))

;; Create lease request
(define-public (request-lease
    (equipment-id uint)
    (start-block uint)
    (end-block uint))
    (let ((equipment-data (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR-EQUIPMENT-NOT-FOUND))
          (availability (unwrap! (map-get? equipment-availability { equipment-id: equipment-id }) ERR-EQUIPMENT-NOT-FOUND))
          (lease-id (var-get next-lease-id))
          (duration (- end-block start-block))
          (daily-rate (get daily-rate equipment-data))
          (total-cost (* daily-rate duration))
          (security-deposit (calculate-security-deposit daily-rate duration))
          (platform-fee (calculate-platform-fee total-cost))
          (total-payment (+ total-cost security-deposit platform-fee)))
        
        ;; Validations
        (asserts! (get is-active equipment-data) ERR-EQUIPMENT-UNAVAILABLE)
        (asserts! (get is-available availability) ERR-EQUIPMENT-UNAVAILABLE)
        (asserts! (is-valid-date-range start-block end-block) ERR-INVALID-DATES)
        (asserts! (not (is-eq tx-sender (get owner equipment-data))) ERR-NOT-AUTHORIZED)
        (asserts! (>= (stx-get-balance tx-sender) total-payment) ERR-INSUFFICIENT-PAYMENT)
        (asserts! (equipment-meets-condition-threshold equipment-id) ERR-MAINTENANCE-REQUIRED)
        
        ;; Transfer payment to escrow
        (unwrap! (stx-transfer? total-payment tx-sender (as-contract tx-sender)) ERR-PAYMENT-FAILED)
        
        ;; Create lease agreement
        (map-set lease-agreements { lease-id: lease-id }
            {
                equipment-id: equipment-id,
                lessor: (get owner equipment-data),
                lessee: tx-sender,
                daily-rate: daily-rate,
                security-deposit: security-deposit,
                start-block: start-block,
                end-block: end-block,
                total-cost: total-cost,
                status: STATUS-PENDING,
                payment-made: total-payment,
                deposit-held: security-deposit,
                created-at: block-height,
                actual-start: none,
                actual-end: none
            })
        
        ;; Set up payment escrow
        (map-set payment-escrow { lease-id: lease-id }
            {
                total-amount: total-payment,
                deposit-amount: security-deposit,
                platform-fee: platform-fee,
                lessor-amount: (- total-cost platform-fee),
                is-released: false,
                release-conditions-met: false
            })
        
        ;; Update availability
        (map-set equipment-availability { equipment-id: equipment-id }
            (merge availability {
                is-available: false,
                current-lease-id: (some lease-id),
                next-available-block: end-block
            }))
        
        ;; Update counters
        (var-set next-lease-id (+ lease-id u1))
        
        (print { event: "lease-requested", lease-id: lease-id, equipment-id: equipment-id, lessee: tx-sender })
        (ok lease-id)))

;; Activate lease (called at start-block)
(define-public (activate-lease (lease-id uint))
    (let ((lease-data (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR-LEASE-NOT-FOUND)))
        (asserts! (>= block-height (get start-block lease-data)) ERR-INVALID-DATES)
        (asserts! (is-eq (get status lease-data) STATUS-PENDING) ERR-LEASE-ALREADY-ACTIVE)
        (asserts! (or (is-eq tx-sender (get lessor lease-data)) (is-eq tx-sender (get lessee lease-data))) ERR-NOT-AUTHORIZED)
        
        ;; Update lease status
        (map-set lease-agreements { lease-id: lease-id }
            (merge lease-data {
                status: STATUS-ACTIVE,
                actual-start: (some block-height)
            }))
        
        (print { event: "lease-activated", lease-id: lease-id })
        (ok true)))

;; Complete lease and process payments
(define-public (complete-lease (lease-id uint))
    (let ((lease-data (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR-LEASE-NOT-FOUND))
          (escrow-data (unwrap! (map-get? payment-escrow { lease-id: lease-id }) ERR-LEASE-NOT-FOUND)))
        (asserts! (>= block-height (get end-block lease-data)) ERR-LEASE-EXPIRED)
        (asserts! (is-eq (get status lease-data) STATUS-ACTIVE) ERR-INVALID-PARAMETERS)
        (asserts! (or (is-eq tx-sender (get lessor lease-data)) (is-eq tx-sender (get lessee lease-data))) ERR-NOT-AUTHORIZED)
        
        ;; Process payments
        (let ((lessor-payment (get lessor-amount escrow-data))
              (platform-fee (get platform-fee escrow-data))
              (deposit-return (get deposit-amount escrow-data)))
            
            ;; Pay lessor
            (unwrap! (as-contract (stx-transfer? lessor-payment tx-sender (get lessor lease-data))) ERR-PAYMENT-FAILED)
            
            ;; Pay platform fee
            (unwrap! (as-contract (stx-transfer? platform-fee tx-sender (var-get platform-treasury))) ERR-PAYMENT-FAILED)
            
            ;; Return security deposit to lessee
            (unwrap! (as-contract (stx-transfer? deposit-return tx-sender (get lessee lease-data))) ERR-PAYMENT-FAILED))
        
        ;; Update lease status
        (map-set lease-agreements { lease-id: lease-id }
            (merge lease-data {
                status: STATUS-COMPLETED,
                actual-end: (some block-height)
            }))
        
        ;; Update equipment availability
        (let ((equipment-id (get equipment-id lease-data)))
            (match (map-get? equipment-availability { equipment-id: equipment-id })
                availability-data (map-set equipment-availability { equipment-id: equipment-id }
                    (merge availability-data {
                        is-available: true,
                        current-lease-id: none
                    }))
                false))
        
        ;; Update user profiles and reputation
        (update-user-reputation (get lessor lease-data) true)
        (update-user-reputation (get lessee lease-data) true)
        
        ;; Update statistics
        (var-set total-leases-completed (+ (var-get total-leases-completed) u1))
        (var-set total-platform-revenue (+ (var-get total-platform-revenue) (get platform-fee escrow-data)))
        
        ;; Update equipment analytics
        (let ((duration (- (get end-block lease-data) (get start-block lease-data))))
            (match (map-get? utilization-analytics { equipment-id: (get equipment-id lease-data) })
                analytics (map-set utilization-analytics { equipment-id: (get equipment-id lease-data) }
                    (merge analytics {
                        total-lease-days: (+ (get total-lease-days analytics) duration)
                    }))
                false))
        
        (print { event: "lease-completed", lease-id: lease-id })
        (ok true)))

;; Submit equipment review
(define-public (submit-review
    (equipment-id uint)
    (lease-id uint)
    (rating uint)
    (review-text (string-ascii 500)))
    (let ((lease-data (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR-LEASE-NOT-FOUND)))
        (asserts! (is-eq (get equipment-id lease-data) equipment-id) ERR-INVALID-PARAMETERS)
        (asserts! (is-eq tx-sender (get lessee lease-data)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status lease-data) STATUS-COMPLETED) ERR-LEASE-NOT-FOUND)
        (asserts! (<= rating u5) ERR-INVALID-PARAMETERS)
        
        ;; Submit review
        (map-set equipment-reviews { equipment-id: equipment-id, reviewer: tx-sender }
            {
                rating: rating,
                review-text: review-text,
                lease-id: lease-id,
                created-at: block-height,
                verified: true
            })
        
        (print { event: "review-submitted", equipment-id: equipment-id, reviewer: tx-sender, rating: rating })
        (ok true)))

;; Schedule maintenance
(define-public (schedule-maintenance
    (equipment-id uint)
    (maintenance-block uint)
    (estimated-duration uint)
    (maintenance-cost uint)
    (maintenance-type (string-ascii 100)))
    (let ((equipment-data (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR-EQUIPMENT-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get owner equipment-data)) ERR-NOT-AUTHORIZED)
        (asserts! (> maintenance-block block-height) ERR-INVALID-DATES)
        
        ;; Schedule maintenance
        (map-set maintenance-schedule { equipment-id: equipment-id }
            {
                next-maintenance-block: maintenance-block,
                maintenance-provider: (some tx-sender),
                estimated-duration: estimated-duration,
                maintenance-cost: maintenance-cost,
                maintenance-type: maintenance-type,
                is-emergency: false
            })
        
        ;; Update availability if maintenance is soon
        (if (<= maintenance-block (+ block-height u1440)) ;; Within 1 day
            (match (map-get? equipment-availability { equipment-id: equipment-id })
                availability (map-set equipment-availability { equipment-id: equipment-id }
                    (merge availability { maintenance-scheduled: true }))
                false)
            true)
        
        (print { event: "maintenance-scheduled", equipment-id: equipment-id, maintenance-block: maintenance-block })
        (ok true)))

;; ===== READ-ONLY FUNCTIONS =====

(define-read-only (get-equipment-details (equipment-id uint))
    (map-get? equipment-registry { equipment-id: equipment-id }))

(define-read-only (get-equipment-availability (equipment-id uint))
    (map-get? equipment-availability { equipment-id: equipment-id }))

(define-read-only (get-lease-details (lease-id uint))
    (map-get? lease-agreements { lease-id: lease-id }))

(define-read-only (get-user-profile (user principal))
    (map-get? user-profiles { user: user }))

(define-read-only (get-equipment-reviews (equipment-id uint) (reviewer principal))
    (map-get? equipment-reviews { equipment-id: equipment-id, reviewer: reviewer }))

(define-read-only (get-utilization-analytics (equipment-id uint))
    (map-get? utilization-analytics { equipment-id: equipment-id }))

(define-read-only (get-maintenance-schedule (equipment-id uint))
    (map-get? maintenance-schedule { equipment-id: equipment-id }))

(define-read-only (get-platform-stats)
    (ok {
        total-equipment-registered: (var-get total-equipment-registered),
        total-leases-completed: (var-get total-leases-completed),
        total-platform-revenue: (var-get total-platform-revenue),
        next-equipment-id: (var-get next-equipment-id),
        next-lease-id: (var-get next-lease-id)
    }))

(define-read-only (calculate-lease-cost (equipment-id uint) (duration uint))
    (match (map-get? equipment-registry { equipment-id: equipment-id })
        equipment-data 
        (let ((daily-rate (get daily-rate equipment-data))
              (total-cost (* daily-rate duration))
              (security-deposit (calculate-security-deposit daily-rate duration))
              (platform-fee (calculate-platform-fee total-cost)))
            (ok {
                daily-rate: daily-rate,
                total-cost: total-cost,
                security-deposit: security-deposit,
                platform-fee: platform-fee,
                total-payment: (+ total-cost security-deposit platform-fee)
            }))
        ERR-EQUIPMENT-NOT-FOUND))

(define-read-only (get-available-equipment-by-category (category uint))
    (ok category)) ;; Simplified for demo - would need additional implementation

(define-read-only (check-equipment-condition (equipment-id uint))
    (match (map-get? equipment-registry { equipment-id: equipment-id })
        equipment-data 
        (ok {
            condition: (get condition equipment-data),
            maintenance-due: (get maintenance-due equipment-data),
            last-maintained: (get last-maintained equipment-data),
            meets-threshold: (equipment-meets-condition-threshold equipment-id)
        })
        ERR-EQUIPMENT-NOT-FOUND))

;; ===== ADMIN FUNCTIONS =====

(define-public (update-platform-treasury (new-treasury principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set platform-treasury new-treasury)
        (ok true)))

(define-public (emergency-pause-equipment (equipment-id uint))
    (let ((equipment-data (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR-EQUIPMENT-NOT-FOUND)))
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        (map-set equipment-registry { equipment-id: equipment-id }
            (merge equipment-data { is-active: false }))
        
        (print { event: "equipment-emergency-paused", equipment-id: equipment-id })
        (ok true)))

;; Initialize contract
(begin
    (print { event: "contract-deployed", owner: CONTRACT-OWNER, block-height: block-height })
    (ok true))